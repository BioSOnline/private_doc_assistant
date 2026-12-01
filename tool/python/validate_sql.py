"""Runs the app's SQLite schema (extracted from sqlite_storage.dart) in Python's
sqlite3, checks FK cascades, and computes keyword-only (FTS5 bm25) eval metrics
on the bundled corpus. Needs poppler-utils (pdftotext) and qpdf.

    python3 tool/python/validate_sql.py
"""
import json, os, re, sqlite3, subprocess, sys
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, HERE)
from reference import chunk, fts_query
import corpus

src = open(os.path.join(ROOT, 'lib/src/infra/storage/sqlite_storage.dart')).read()
schema = re.search(r"db\.execute\('''(.*?)'''\);", src, re.S).group(1)
db = sqlite3.connect(':memory:')
db.execute('PRAGMA foreign_keys = ON')
db.executescript(schema)
print('schema OK; sqlite', sqlite3.sqlite_version)

docs = {}
def pdf_pages(name):
    pdf = os.path.join(ROOT, 'assets/sample_corpus', name)
    n = int(subprocess.run(['qpdf','--show-npages',pdf],capture_output=True,text=True).stdout)
    return [(i, subprocess.run(['pdftotext','-f',str(i),'-l',str(i),pdf,'-'],capture_output=True,text=True).stdout) for i in range(1,n+1)]
docs[corpus.H] = pdf_pages(corpus.H)
docs[corpus.M] = pdf_pages(corpus.M)
docs[corpus.A] = [(1, corpus.ATLAS_NOTES)]
docs[corpus.S] = [(1, corpus.SOURDOUGH_LOG)]
chunk_meta = {}
total = 0
for fname, pages in docs.items():
    cur = db.execute("INSERT INTO documents (title, file_name, source_type, page_count, sha256, imported_at) VALUES (?, ?, ?, ?, ?, ?)", (fname, fname, 'pdf', len(pages), 'sha'+fname, 0))
    doc_id = cur.lastrowid
    for c in chunk(pages):
        cur = db.execute('INSERT INTO chunks (doc_id, ordinal, text, page_start, page_end, primary_page) VALUES (?, ?, ?, ?, ?, ?)', (doc_id, c['ordinal'], c['text'], c['page_start'], c['page_end'], c['primary']))
        cid = cur.lastrowid
        db.execute('INSERT INTO chunks_fts (rowid, text) VALUES (?, ?)', (cid, c['text']))
        chunk_meta[cid] = (fname, c['page_start'], c['page_end'])
        total += 1
print('chunks', total, {f: sum(1 for v in chunk_meta.values() if v[0]==f) for f in docs})
q = 'SELECT rowid, bm25(chunks_fts) AS score FROM chunks_fts WHERE chunks_fts MATCH ? ORDER BY score, rowid LIMIT ?'
ev = json.load(open(os.path.join(ROOT, 'assets/eval/eval_set.json')))
r1 = r5 = mrr = 0
misses = []
for item in ev:
    m = fts_query(item['question'])
    rows = db.execute(q, (m, 10)).fetchall() if m else []
    rank = None
    for i, (cid, s) in enumerate(rows, 1):
        f, ps, pe = chunk_meta[cid]
        if f == item['doc'] and ps <= item['page'] <= pe:
            rank = i; break
    if rank == 1: r1 += 1
    if rank and rank <= 5: r5 += 1
    if rank: mrr += 1 / rank
    if not rank or rank > 5: misses.append((item['id'], item['question'], rank))
n = len(ev)
print(f'keyword-only (FTS5 bm25, porter): R@1={r1/n:.3f} R@5={r5/n:.3f} MRR@10={mrr/n:.3f}')
for m in misses: print('  miss', m)
# FK cascade check
db.execute('INSERT INTO chunk_vectors (chunk_id, doc_id, dim, vector) VALUES (1, 1, 1, x\'00000000\')')
db.execute('DELETE FROM documents WHERE id = 1')
print('cascade ok:', db.execute('SELECT COUNT(*) FROM chunk_vectors').fetchone()[0] == 0)
print('settings upsert:', db.execute("INSERT OR REPLACE INTO settings (key, value) VALUES ('a','1')").rowcount)
print('sqlite_master check:', db.execute("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'chunk_vec'").fetchall())
