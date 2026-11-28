"""Score a cleanup run against what Wispr Flow produced for the same raw transcripts.

Usage: python3 tools/score_wispr.py data/wispr/out-<name>.jsonl [...]
Each line needs "raw", "output" and "wispr". Distance is word error rate against Wispr's text.
"""
import json, re, sys

def words(s):
    return re.findall(r"[a-z0-9']+", s.lower().replace("’", "'"))

def wer(hyp, ref):
    h, r = words(hyp), words(ref)
    prev = list(range(len(h) + 1))
    for i, rw in enumerate(r, 1):
        cur = [i]
        for j, hw in enumerate(h, 1):
            cur.append(min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (rw != hw)))
        prev = cur
    return prev[-1] / max(len(r), 1)

for path in sys.argv[1:]:
    rows = [json.loads(l) for l in open(path)]
    raw = [wer(r["raw"], r["wispr"]) for r in rows]
    ours = [wer(r["output"], r["wispr"]) for r in rows]
    closer = sum(o < b - 1e-9 for o, b in zip(ours, raw))
    further = sum(o > b + 1e-9 for o, b in zip(ours, raw))
    untouched = sum(words(r["output"]) == words(r["raw"]) for r in rows)
    rejected = sum(bool(r.get("rejections")) for r in rows)
    secs = [r["seconds"] for r in rows if "seconds" in r]
    print(f"{path}: n={len(rows)} raw={sum(raw)/len(raw):.3f} ours={sum(ours)/len(ours):.3f} "
          f"closer={closer} further={further} untouched={untouched} guard-rejected={rejected}"
          + (f" median-seconds={sorted(secs)[len(secs)//2]:.1f}" if secs else ""))
