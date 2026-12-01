"""Generate the bundled sample corpus (PDF via headless Chrome) and eval sets.

    CHROME=/path/to/chrome python3 tool/python/gen_corpus.py .
"""
import html
import json
import os
import subprocess
import sys

sys.path.insert(0, os.path.dirname(__file__))
import corpus  # noqa: E402

OUT = sys.argv[1]
CORPUS_DIR = os.path.join(OUT, "assets", "sample_corpus")
EVAL_DIR = os.path.join(OUT, "assets", "eval")
os.makedirs(CORPUS_DIR, exist_ok=True)
os.makedirs(EVAL_DIR, exist_ok=True)
CHROME = os.environ.get("CHROME", "google-chrome")


def make_pdf(title, pages, out_name):
    parts = []
    for i, text in enumerate(pages):
        brk = "break-after: page;" if i < len(pages) - 1 else ""
        heading = f"<h1>{html.escape(title)}</h1>" if i == 0 else ""
        parts.append(f'<section style="{brk}">{heading}<p>{html.escape(text)}</p></section>')
    doc = (
        "<html><head><meta charset='utf-8'><style>"
        "body{font-family:'DejaVu Sans',Arial,sans-serif;font-size:11pt;line-height:1.45;margin:0}"
        "h1{font-size:16pt} @page{size:A4;margin:22mm}"
        "</style></head><body>" + "".join(parts) + "</body></html>"
    )
    tmp_html = os.path.join("/tmp", out_name + ".html")
    with open(tmp_html, "w", encoding="utf-8") as f:
        f.write(doc)
    out_pdf = os.path.join(CORPUS_DIR, out_name)
    subprocess.run(
        [CHROME, "--headless", "--no-sandbox", "--disable-gpu", "--no-pdf-header-footer",
         f"--print-to-pdf={out_pdf}", "file://" + tmp_html],
        check=True, capture_output=True,
    )
    # Verify one source page == one PDF page and the text round-trips.
    for i, text in enumerate(pages, start=1):
        got = subprocess.run(["pdftotext", "-f", str(i), "-l", str(i), out_pdf, "-"],
                             check=True, capture_output=True, text=True).stdout
        got_words = got.split()
        want_words = text.split()
        tail = " ".join(want_words[-6:])
        assert tail in " ".join(got_words), f"{out_name} p{i}: page text not where expected"
    n_pages = subprocess.run(["qpdf", "--show-npages", out_pdf], check=True,
                             capture_output=True, text=True).stdout.strip()
    assert int(n_pages) == len(pages), (out_name, n_pages)
    print(f"{out_name}: {n_pages} pages OK")


make_pdf(corpus.HANDBOOK_TITLE, corpus.HANDBOOK, corpus.H)
make_pdf(corpus.MANUAL_TITLE, corpus.MANUAL, corpus.M)
with open(os.path.join(CORPUS_DIR, corpus.A), "w", encoding="utf-8") as f:
    f.write(corpus.ATLAS_NOTES)
with open(os.path.join(CORPUS_DIR, corpus.S), "w", encoding="utf-8") as f:
    f.write(corpus.SOURDOUGH_LOG)

assert len(corpus.EVAL) == 50, len(corpus.EVAL)
eval_set = [
    {"id": f"q{i:02d}", "question": q, "doc": d, "page": p}
    for i, (q, d, p) in enumerate(corpus.EVAL, start=1)
]
with open(os.path.join(EVAL_DIR, "eval_set.json"), "w", encoding="utf-8") as f:
    json.dump(eval_set, f, indent=2)
with open(os.path.join(EVAL_DIR, "unanswerable.json"), "w", encoding="utf-8") as f:
    json.dump([{"id": f"u{i:02d}", "question": q} for i, q in enumerate(corpus.UNANSWERABLE, 1)],
              f, indent=2)
print("eval sets written:", len(eval_set), len(corpus.UNANSWERABLE))
