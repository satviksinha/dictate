"""Compare Apple's transcripts of the Wispr clips with Wispr Flow's own raw transcript.

Usage: python3 tools/score_stt.py data/wispr/apple-stt-keyboard.jsonl [engine ...]
Wispr's raw transcript (data/wispr/pairs.jsonl, "asr") comes from a large cloud model, so it is a
stand-in for what was said, not the truth: a difference is either Apple's mistake or Wispr's.
"""
import json, re, sys

def words(s):
    return re.findall(r"[a-z0-9']+", s.lower().replace("’", "'"))

def distance(h, r):
    prev = list(range(len(h) + 1))
    for i, rw in enumerate(r, 1):
        cur = [i]
        for j, hw in enumerate(h, 1):
            cur.append(min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (rw != hw)))
        prev = cur
    return prev[-1]

reference = {}
for line in open("data/wispr/pairs.jsonl"):
    row = json.loads(line)
    reference[row["id"]] = row["asr"]

rows = [json.loads(l) for l in open(sys.argv[1])]
engines = sys.argv[2:] or [k for k in rows[0] if not k.endswith(("Seconds", "Error")) and k != "id"]
rows = [r for r in rows if r["id"] in reference]
total = sum(len(words(reference[r["id"]])) for r in rows)
print(f"{len(rows)} clips, {total} words in Wispr's transcripts")
for engine in engines:
    errors = sum(distance(words(r.get(engine, "")), words(reference[r["id"]])) for r in rows)
    failed = sum(f"{engine}Error" in r or not r.get(engine) for r in rows)
    worst = sorted(rows, key=lambda r: -distance(words(r.get(engine, "")), words(reference[r["id"]])) / max(len(words(reference[r["id"]])), 1))[:3]
    print(f"{engine:10} {errors / total:6.1%} words differ   empty or failed: {failed}")
    for r in worst:
        ref = words(reference[r["id"]])
        print(f"    {distance(words(r.get(engine, '')), ref) / max(len(ref), 1):5.0%}  {r['id'][:8]}  {len(ref)} words")
