"""Run the open model over raw transcripts with the app's own prompt, for replay through the guard.

Usage: <mlx python> tools/qwen_run.py <prompt.json> <out.jsonl> <input.jsonl>...
<prompt.json> comes from `apple-clean dump`. Inputs have "raw" or "asr" per line (at most 150 words used).
The probes in the prompt file are run too. Then: REPLAY=<out.jsonl> apple-clean ...
"""
import json, sys, time
from mlx_lm import load, generate
from mlx_lm.sample_utils import make_sampler

MODEL = "mlx-community/Qwen3.5-2B-4bit"
prompt = json.load(open(sys.argv[1]))
raws = list(prompt["probes"])
for path in sys.argv[3:]:
    for line in open(path):
        row = json.loads(line)
        raw = row.get("raw") or row.get("asr")
        if raw and len(raw.split()) <= 150:
            raws.append(raw)
model, tok = load(MODEL)
with open(sys.argv[2], "w") as out:
    for i, raw in enumerate(dict.fromkeys(raws)):
        messages = [{"role": "system", "content": prompt["instructions"]}]
        for ex in prompt["examples"]:
            messages += [{"role": "user", "content": ex["transcript"]}, {"role": "assistant", "content": ex["tidied"]}]
        messages.append({"role": "user", "content": f"<transcript>\n{raw}\n</transcript>"})
        text = tok.apply_chat_template(messages, add_generation_prompt=True, tokenize=False, enable_thinking=False)
        started = time.time()
        answer = generate(model, tok, prompt=text, max_tokens=len(raw.split()) * 2 + 32,
                          sampler=make_sampler(temp=0.0), verbose=False).strip()
        out.write(json.dumps({"raw": raw, "model": answer, "seconds": round(time.time() - started, 2)}, ensure_ascii=False) + "\n")
        print(i + 1, file=sys.stderr)
