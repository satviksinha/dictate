"""Run S1-mini by Superwhisper (MLX 4-bit) over raw transcripts, for replay through the guard.

Usage: <mlx python> tools/s1_run.py <prompt.json> <out.jsonl> <styling> <structure> <input.jsonl>...
<prompt.json> comes from `apple-clean dump`; only its probes are used, because S1-mini takes its
own fixed system prompt and a control line. Inputs have "raw" or "asr" per line (at most 150
words used). Then: REPLAY=<out.jsonl> apple-clean ...
"""
import json, sys, time
import mlx.core as mx
from mlx_lm import load, generate
from mlx_lm.sample_utils import make_sampler

MODEL = "mlx-community/S1-mini-MLX-4bit"
REVISION = "5cbd7aec3401144f88a331d385c40b65fd2548eb"
# The model card's wording. The model was trained on exactly this and garbles its output without it.
SYSTEM = (
    "You are a text normalizer for speech-to-text transcripts. The input begins "
    "with a control line specifying the styling, structure, and context settings; "
    "clean the transcript to match those settings and output only the cleaned text."
)
probes = json.load(open(sys.argv[1]))["probes"]
styling, structure = sys.argv[3], sys.argv[4]
control = f"[Styling: {styling}] [Structure: {structure}] [Context: general]"
raws = list(probes)
for path in sys.argv[5:]:
    for line in open(path):
        row = json.loads(line)
        raw = row.get("raw") or row.get("asr")
        if raw and len(raw.split()) <= 150:
            raws.append(raw)
model, tok = load(MODEL, revision=REVISION)
seconds = []
with open(sys.argv[2], "w") as out:
    for i, raw in enumerate(dict.fromkeys(raws)):
        messages = [{"role": "system", "content": SYSTEM}, {"role": "user", "content": f"{control}\n{raw}"}]
        text = tok.apply_chat_template(messages, add_generation_prompt=True, tokenize=False, enable_thinking=False)
        started = time.time()
        answer = generate(model, tok, prompt=text, max_tokens=len(raw.split()) * 2 + 32,
                          sampler=make_sampler(temp=0.0), verbose=False).strip()
        seconds.append(time.time() - started)
        out.write(json.dumps({"raw": raw, "model": answer, "seconds": round(seconds[-1], 2)}, ensure_ascii=False) + "\n")
seconds.sort()
print(f"{len(seconds)} transcripts, median {seconds[len(seconds) // 2]:.2f} s, max {seconds[-1]:.2f} s, "
      f"peak memory {mx.get_peak_memory() / 1e9:.2f} GB", file=sys.stderr)
