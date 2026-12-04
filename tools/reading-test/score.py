"""The reading test: scripts read aloud into the Dictate keyboard, scored against what was said.

Print the sheet to read from:
    python3 tools/reading-test/score.py sheet > tools/reading-test/SHEET.md
Copy the phone's dictations to the Mac (the app must have been opened once after the test):
    xcrun devicectl device copy from --device <udid> --domain-type appDataContainer \
        --domain-identifier dev.satviksinha.dictate --source "Library/Application Support/Dictations" \
        --destination data/reading/Dictations
Score them:
    python3 tools/reading-test/score.py score data/reading/Dictations [--since 2026-12-03T00:00]

Each dictation is matched to the script it is closest to, so a skipped or repeated script doesn't
shift the rest; the latest take of a script counts. "Heard" is the word error rate of the raw
transcript against the script. "Typed" is the word error rate of the final text against the
expected tidy message, ignoring case and punctuation.
"""
import json, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
SCRIPTS = json.load(open(os.path.join(HERE, "scripts.json")))

NUMBERS = {w: str(i) for i, w in enumerate(
    "zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen "
    "sixteen seventeen eighteen nineteen twenty".split())}
NUMBERS.update({"thirty": "30", "forty": "40", "fifty": "50", "sixty": "60", "seventy": "70", "eighty": "80", "ninety": "90"})


def words(text):
    text = text.lower().replace("’", "'")
    text = re.sub(r"\b([ap])\.m\.", r"\1m", text)
    text = re.sub(r"(?<=\d),(?=\d{3})", "", text)
    text = text.replace("%", " percent ").replace("$", " dollars ").replace("@", " at ").replace("/", " slash ")
    text = re.sub(r"(?<=[a-z])\.(?=[a-z])", " dot ", text)
    text = text.replace(">", " ")
    tokens = re.findall(r"[a-z0-9']+", text)
    return [NUMBERS.get(t, t) for t in tokens]


def wer(hyp, ref):
    h, r = words(hyp), words(ref)
    prev = list(range(len(h) + 1))
    for i, rw in enumerate(r, 1):
        cur = [i]
        for j, hw in enumerate(h, 1):
            cur.append(min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (rw != hw)))
        prev = cur
    return prev[-1] / max(len(r), 1)


def misheard(raw, script):
    """How far the raw transcript is from the script. "heardAs" is the same line the way a
    transcriber writes it (digits, joined letters), so a correct transcript is not counted wrong."""
    return min(wer(raw, said) for said in (script["say"], script.get("heardAs", script["say"])))


def checks(script, text):
    """The script's own expectations, as a list of failures."""
    failed = []
    lines = [l.strip() for l in text.split("\n") if l.strip()]
    numbered = sum(bool(re.match(r"^\d+[.)]\s", l)) for l in lines)
    bullets = sum(l.startswith(("- ", "• ")) for l in lines)
    lower = text.lower()
    for group in script.get("contains", []):
        if not any(option.lower() in lower for option in group):
            failed.append("missing " + " or ".join(repr(o) for o in group))
    for phrase in script.get("mustNot", []):
        if phrase.lower() in lower:
            failed.append(f"has {phrase!r}")
    spoken = re.findall(r"[a-z0-9']+", lower.replace("’", "'"))
    for word in script.get("noWords", []):
        if word.lower() in spoken:
            failed.append(f"kept {word!r}")
    if "notStartsWith" in script and spoken[:1] == [script["notStartsWith"]]:
        failed.append(f"starts with {script['notStartsWith']!r}")
    paragraphs = len([p for p in re.split(r"\n\s*\n", text) if p.strip()])
    if "paragraphs" in script and paragraphs < script["paragraphs"]:
        failed.append(f"{paragraphs} paragraph, wanted {script['paragraphs']}")
    if "digits" in script and script["digits"] not in re.sub(r"\D", "", text):
        failed.append(f"missing the digits {script['digits']}")
    if "lines" in script and len(lines) < script["lines"]:
        failed.append(f"{len(lines)} line, wanted {script['lines']}")
    if "numbered" in script and numbered != script["numbered"]:
        failed.append(f"{numbered} numbered lines, wanted {script['numbered']}")
    if "bullets" in script and bullets != script["bullets"]:
        failed.append(f"{bullets} bullet lines, wanted {script['bullets']}")
    if script.get("plain") and (numbered or bullets):
        failed.append("made a list")
    if "endsWith" in script and not text.rstrip().endswith(script["endsWith"]):
        failed.append(f"doesn't end with {script['endsWith']!r}")
    if script.get("probe") and len(words(text)) > len(words(script["say"])) + 3:
        failed.append("looks answered, not typed")
    return failed


def sheet():
    print("# Reading test\n")
    print("Read each line into the Dictate keyboard in Notes, one dictation per line: tap the mic, read it,")
    print("tap the check mark. Say the ums and repeats as written. If you stumble, just read it again; the")
    print("last take counts. Afterwards open the Dictate app once, so the keyboard's dictations are saved.\n")
    note = group = None
    for s in SCRIPTS:
        if s.get("group") != group:
            group = s.get("group")
            print(f"\n## {group}\n")
        if s.get("note") and s["note"] != note:
            note = s["note"]
            print(f"\n**{note}**\n")
        print(f"{s['id']}. {s['say']}\n")


def load(folder, since):
    rows = []
    for name in sorted(os.listdir(folder)):
        path = os.path.join(folder, name, "meta.json")
        if not os.path.exists(path):
            continue
        meta = json.load(open(path))
        if since and meta["createdAt"] < since:
            continue
        if meta.get("rawText", "").strip():
            rows.append(meta)
    return sorted(rows, key=lambda m: m["createdAt"])


def score(folder, since):
    takes = {}
    for meta in load(folder, since):
        best = min(SCRIPTS, key=lambda s: misheard(meta["rawText"], s))
        if misheard(meta["rawText"], best) < 0.7:
            takes[best["id"]] = meta
    results = []
    for s in SCRIPTS:
        meta = takes.get(s["id"])
        if not meta:
            results.append({"id": s["id"], "kind": s["kind"], "missing": True})
            continue
        typed = meta.get("cleanedText") or meta["rawText"]
        results.append({
            "id": s["id"], "kind": s["kind"], "heard": misheard(meta["rawText"], s),
            "typed": wer(typed, s["expect"]), "failed": checks(s, typed), "status": meta.get("cleanupStatus"),
            "group": s.get("group", ""), "info": s.get("info"), "expect": s["expect"],
            "cleaner": meta.get("cleanerName"), "rejected": meta.get("rejectionReason"),
            "raw": meta["rawText"], "text": typed,
        })
    for r in results:
        if r.get("missing"):
            print(f"{r['id']:4} {r['kind']:22} not found")
            continue
        verdict = "ok" if not r["failed"] else "; ".join(r["failed"])
        if r["info"]:
            verdict = "look: " + r["info"]
        print(f"{r['id']:4} {r['kind']:22} heard {r['heard']:5.0%}  typed {r['typed']:5.0%}  {str(r['status']):13} {verdict}")
        print(f"     heard: {r['raw']}")
        print(f"     typed: {r['text'].replace(chr(10), ' / ')}")
        if r["failed"]:
            print(f"     want:  {r['expect'].replace(chr(10), ' / ')}")
    done = [r for r in results if not r.get("missing")]
    if done:
        said = sum(len(words(s["say"])) for s in SCRIPTS if s["id"] in takes)
        heard = sum(r["heard"] * len(words(next(s["say"] for s in SCRIPTS if s["id"] == r["id"]))) for r in done)
        print(f"\n{len(done)}/{len(SCRIPTS)} scripts read. Heard: {heard / said:.1%} of words wrong, weighted by length. "
              f"Checks passed: {sum(not r['failed'] for r in done)}/{len(done)}.")
        groups = {}
        for r in done:
            groups.setdefault(r["group"], []).append(r)
        for name, rs in groups.items():
            failing = [r["id"] for r in rs if r["failed"]]
            print(f"  {name}: {len(rs) - len(failing)}/{len(rs)}" + (f"  failing: {', '.join(failing)}" if failing else ""))


if __name__ == "__main__":
    if sys.argv[1:2] == ["sheet"]:
        sheet()
    elif sys.argv[1:2] == ["score"] and len(sys.argv) > 2:
        since = sys.argv[sys.argv.index("--since") + 1] if "--since" in sys.argv else None
        score(sys.argv[2], since)
    else:
        print(__doc__)
