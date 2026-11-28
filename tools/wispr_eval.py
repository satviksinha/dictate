"""Run our cleanup prompt over Wispr Flow's raw transcripts and compare with what Wispr produced.

Usage: <mlx python> tools/wispr_eval.py <model-id> [prompt-name] [max_words]
Reads data/wispr/pairs.jsonl (private, git-ignored). Writes data/wispr/out-<model>.jsonl.
"""
import json, re, sys, time
from mlx_lm import load, generate
from mlx_lm.sample_utils import make_sampler
from prompt_lab import messages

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

def main():
    model_id = sys.argv[1]
    prompt_name = sys.argv[2] if len(sys.argv) > 2 else "v3"
    max_words = int(sys.argv[3]) if len(sys.argv) > 3 else 150
    pairs = [json.loads(l) for l in open("data/wispr/pairs.jsonl")]
    pairs = [p for p in pairs if len(p["asr"].split()) <= max_words]
    model, tok = load(model_id)
    out_path = f"data/wispr/out-{model_id.split('/')[-1]}-{prompt_name}.jsonl"
    base, ours, secs = [], [], []
    with open(out_path, "w") as f:
        for p in pairs:
            raw = p["asr"]
            try:
                prompt = tok.apply_chat_template(messages(prompt_name, raw), add_generation_prompt=True, tokenize=False, enable_thinking=False)
            except TypeError:
                prompt = tok.apply_chat_template(messages(prompt_name, raw), add_generation_prompt=True, tokenize=False)
            t = time.time()
            out = generate(model, tok, prompt=prompt, max_tokens=len(raw.split()) * 2 + 32,
                           sampler=make_sampler(temp=0.0), verbose=False).strip()
            secs.append(time.time() - t)
            b, o = wer(raw, p["formatted"]), wer(out, p["formatted"])
            base.append(b); ours.append(o)
            f.write(json.dumps({"id": p["id"], "raw": raw, "output": out, "wispr": p["formatted"],
                                "werRaw": round(b, 3), "werOurs": round(o, 3)}, ensure_ascii=False) + "\n")
    n = len(pairs)
    secs.sort()
    print(f"{model_id} / {prompt_name}: n={n}")
    print(f"  left untouched: {sum(json.loads(l)['output'].strip() == json.loads(l)['raw'].strip() for l in open(out_path))}")
    print(f"  word distance to Wispr's text, raw transcript: mean {sum(base)/n:.3f}")
    print(f"  word distance to Wispr's text, our cleanup:    mean {sum(ours)/n:.3f}")
    print(f"  closer than raw: {sum(o < b for o, b in zip(ours, base))}, same: {sum(o == b for o, b in zip(ours, base))}, further: {sum(o > b for o, b in zip(ours, base))}")
    print(f"  identical words to Wispr: {sum(o == 0 for o in ours)} of {n}")
    print(f"  seconds: median {secs[n//2]:.1f}, max {secs[-1]:.1f}")
    print(f"  wrote {out_path}")

if __name__ == "__main__":
    main()
