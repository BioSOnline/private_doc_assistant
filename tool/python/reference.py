"""Python reference implementations used to cross-check the Dart unit tests."""
import math
import re

TOKEN = re.compile(r"[^\W_]+", re.UNICODE)
STOP = set("""a an and are as at be but by can could did do does for from had has have how i
if in into is it its me my of on or our should so than that the their them then there these
they this to was we were what when where which who why will with would you your""".split())


def tokenize(t):
    return TOKEN.findall(t.lower())


def content_tokens(t):
    return [x for x in tokenize(t) if x not in STOP]


def fts_query(q, max_terms=16):
    seen, out = set(), []
    for t in content_tokens(q):
        if t not in seen:
            seen.add(t)
            out.append(f'"{t}"')
            if len(out) == max_terms:
                break
    return " OR ".join(out) if out else None


def clean(raw):
    t = raw.replace("\r\n", "\n").replace("­", "")
    t = re.sub(r"(\w)-\s*\n\s*(\w)", r"\1\2", t)
    t = re.sub(r"[\u0000-\u0008\u000B\u000C\u000E-\u001F]", " ", t)
    return re.sub(r"\s+", " ", t).strip()


def chunk(pages, size=120, overlap=30, min_words=30):
    words, wp = [], []
    for num, text in pages:
        c = clean(text)
        if not c:
            continue
        for w in c.split(" "):
            words.append(w)
            wp.append(num)
    out = []
    start = 0
    stride = size - overlap
    while start < len(words):
        end = min(start + size, len(words))
        if len(words) - end < min_words:
            end = len(words)
        counts = {}
        for i in range(start, end):
            counts[wp[i]] = counts.get(wp[i], 0) + 1
        best, bc = wp[start], -1
        for p, c in counts.items():
            if c > bc:
                best, bc = p, c
        out.append(dict(ordinal=len(out), text=" ".join(words[start:end]), page_start=wp[start],
                        page_end=wp[end - 1], primary=best, start=start, end=end))
        if end == len(words):
            break
        start += stride
    return out


class BM25:
    def __init__(self, k1=1.2, b=0.75):
        self.k1, self.b = k1, b
        self.tf, self.dl, self.post = {}, {}, {}

    def add(self, i, text):
        toks = tokenize(text)
        tf = {}
        for t in toks:
            tf[t] = tf.get(t, 0) + 1
        self.tf[i] = tf
        self.dl[i] = len(toks)
        for t in tf:
            self.post.setdefault(t, set()).add(i)

    def idf(self, t):
        n = len(self.post.get(t, ()))
        N = len(self.dl)
        return math.log(1 + (N - n + 0.5) / (n + 0.5))

    def rank(self, q, limit=10):
        N = len(self.dl)
        if N == 0:
            return []
        avg = sum(self.dl.values()) / N
        scores = {}
        for t in set(content_tokens(q)):
            if t not in self.post:
                continue
            idf = self.idf(t)
            for i in self.post[t]:
                tf = self.tf[i][t]
                norm = self.k1 * (1 - self.b + self.b * self.dl[i] / avg)
                scores[i] = scores.get(i, 0) + idf * tf * (self.k1 + 1) / (tf + norm)
        return sorted(scores.items(), key=lambda kv: (-kv[1], kv[0]))[:limit]


def rrf(rankings, k=60, weights=None, limit=None):
    weights = weights or {}
    scores, ranks = {}, {}
    for label, ids in rankings.items():
        w = weights.get(label, 1.0)
        seen, r = set(), 0
        for i in ids:
            if i in seen:
                continue
            seen.add(i)
            r += 1
            scores[i] = scores.get(i, 0) + w / (k + r)
            ranks.setdefault(i, {})[label] = r
    out = sorted(scores, key=lambda i: (-scores[i], min(ranks[i].values()), i))
    if limit:
        out = out[:limit]
    return [(i, scores[i]) for i in out]


def percentile(vals, p):
    s = sorted(vals)
    if len(s) == 1:
        return s[0]
    pos = p / 100 * (len(s) - 1)
    lo, hi = math.floor(pos), math.ceil(pos)
    return s[lo] + (s[hi] - s[lo]) * (pos - lo)


def confidence(top_sim, dense_ids, kw_ids, empty=False, floor=0.45, ceil=0.80, depth=5):
    if empty:
        return 0.0
    kw_found = len(kw_ids) > 0
    if top_sim is None:
        return 0.5 if kw_found else 0.0
    s = min(1.0, max(0.0, (top_sim - floor) / (ceil - floor)))
    d = set(dense_ids[:depth])
    kk = set(kw_ids[:depth])
    agree = 0.0 if not d else len(d & kk) / len(d)
    return 0.6 * s + 0.25 * agree + 0.15 * (1 if kw_found else 0)
