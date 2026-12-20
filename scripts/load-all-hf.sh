#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
#
# load-all-hf.sh v3 — download HF datasets via direct resolve URLs,
# store each row as {source_url, content, checksum} in training_data.
# content = JSON line {"input":..., "output":...} (parsed by training.c).

set -u
export PATH=/usr/lib/postgresql/19/bin:$PATH
OUT=/root/GNU-AI/hf-data
mkdir -p "$OUT"
say() { printf '%s\n' "$*"; }

hf_dl() {
    ds="$1"; file="$2"; dest="$3"
    url="https://huggingface.co/datasets/$ds/resolve/main/$file"
    say "→ GET $url"
    curl -sL --max-time 180 -o "$dest" "$url"
    sz=$(wc -c < "$dest" 2>/dev/null || echo 0)
    say "  $sz bytes"
    [ "$sz" -lt 100 ] && say "  (too small, probably 404)"
}

# Convert to NDJSON where each line is a content string (JSON-encoded {input,output})
hf_convert() {
    src="$1"; out="$2"; tag="$3"; kind="$4"; max="$5"
    python3 - "$src" "$out" "$tag" "$kind" "$max" << 'PYEOF'
import json, sys
src, out, tag, kind, maxr = sys.argv[1:6]
maxr = int(maxr)
n = 0
def emit(f, inp, outp):
    global n
    if n >= maxr: return False
    content = json.dumps({"input": str(inp)[:4000], "output": str(outp)[:4000], "kind": kind}, ensure_ascii=False)
    f.write(json.dumps({"source_url": tag, "content": content}) + "\n")
    n += 1
    return True

with open(out, "w") as f:
    if src.endswith(".jsonl"):
        for line in open(src, encoding="utf-8", errors="replace"):
            if n >= maxr: break
            line = line.strip()
            if not line: continue
            try: r = json.loads(line)
            except: continue
            inp = r.get("instruction") or r.get("question") or r.get("input") or r.get("prompt") or ""
            outp = r.get("output") or r.get("answer") or r.get("response") or r.get("code") or ""
            if isinstance(r.get("messages"), list):
                msgs = r["messages"]
                inp = " ".join(m.get("content","") for m in msgs if m.get("role") in ("user","human")) or inp
                outp = " ".join(m.get("content","") for m in msgs if m.get("role") in ("assistant","gpt")) or outp
            if r.get("instruction") and r.get("output"):
                inp = (str(r.get("instruction","")) + " " + str(r.get("input",""))).strip()
                outp = r.get("output","")
            emit(f, inp, outp)
    elif src.endswith(".json"):
        try:
            raw = open(src, encoding="utf-8", errors="replace").read()
            data = json.loads(raw)
        except:
            data = []
            for l in raw.split("\n"):
                l = l.strip()
                if l.startswith("{"):
                    try: data.append(json.loads(l))
                    except: pass
        if isinstance(data, dict):
            for k in ("data","rows","examples"):
                if k in data and isinstance(data[k], list):
                    data = data[k]; break
            else:
                data = [data]
        for r in data:
            if n >= maxr: break
            if not isinstance(r, dict): continue
            inp = r.get("instruction") or r.get("question") or r.get("input") or r.get("prompt") or r.get("text") or ""
            outp = r.get("output") or r.get("answer") or r.get("response") or r.get("code") or r.get("content") or ""
            if isinstance(r.get("messages"), list):
                msgs = r["messages"]
                inp = " ".join(m.get("content","") for m in msgs if m.get("role") in ("user","human")) or inp
                outp = " ".join(m.get("content","") for m in msgs if m.get("role") in ("assistant","gpt")) or outp
            if r.get("instruction") and r.get("output"):
                inp = (str(r.get("instruction","")) + " " + str(r.get("input",""))).strip()
                outp = r.get("output","")
            emit(f, inp, outp)
print(f"  {n} rows -> {out}", file=sys.stderr)
PYEOF
}

# Ingest NDJSON (each line = {"source_url":..., "content":...}) via python → psql
ingest() {
    f="$1"; tag="$2"
    [ -s "$f" ] || { say "  SKIP $tag (empty)"; return; }
    n=$(wc -l < "$f" 2>/dev/null || echo 0)
    say "  ingest $tag: $n rows"
    # Use python to generate proper SQL INSERTs with escaping
    python3 - "$f" << 'PYEOF' | psql -h 127.0.0.1 -U gnuai -d gnuai -q 2>&1 | grep -vE "NOTICE|INSERT 0" | head -5
import json, sys, hashlib
src = sys.argv[1]
print("BEGIN;")
for line in open(src, encoding="utf-8", errors="replace"):
    try:
        r = json.loads(line)
        url = r.get("source_url","").replace("'","''")
        content = r.get("content","").replace("'","''")
        ck = hashlib.sha256((content or "").encode()).hexdigest()
        print(f"INSERT INTO training_data (source_url, http_status, content, checksum) VALUES ('{url}', 200, '{content}', '{ck}') ON CONFLICT (checksum) DO NOTHING;")
    except: pass
print("COMMIT;")
PYEOF
    say "  done $tag"
}

# ===== DATASETS =====
# Each entry: dataset|file|tag|kind|max

say "=== 1/10 llamafactory/tiny-supervised-dataset (EN 300) ==="
hf_dl "llamafactory/tiny-supervised-dataset" "train.json" "$OUT/d1.json"
hf_convert "$OUT/d1.json" "$OUT/d1.ndjson" "hf://llamafactory/tiny-supervised-dataset" "qa" 300
ingest "$OUT/d1.ndjson" "tiny-supervised"

say "=== 2/10 kloodia/alpaca_french (FR 8000) ==="
hf_dl "kloodia/alpaca_french" "alpaca_french.jsonl" "$OUT/d2.jsonl"
hf_convert "$OUT/d2.jsonl" "$OUT/d2.ndjson" "hf://kloodia/alpaca_french" "qa-fr" 8000
ingest "$OUT/d2.ndjson" "alpaca_french"

say "=== 3/10 iamtarun/python_code_instructions_18k (CODE 8000) ==="
hf_dl "iamtarun/python_code_instructions_18k_alpaca" "python_code_instructions_18k_alpaca.json" "$OUT/d3.json"
# Try alternative paths
[ ! -s "$OUT/d3.json" ] || [ "$(wc -c < "$OUT/d3.json")" -lt 100 ] && hf_dl "iamtarun/python_code_instructions_18k_alpaca" "dataset.json" "$OUT/d3.json"
hf_convert "$OUT/d3.json" "$OUT/d3.ndjson" "hf://iamtarun/python_code_instructions_18k_alpaca" "code" 8000
ingest "$OUT/d3.ndjson" "python_code"

say "=== 4/10 yahma/alpaca-cleaned (EN 8000) ==="
hf_dl "yahma/alpaca-cleaned" "alpaca_data_cleaned.json" "$OUT/d4.json"
hf_convert "$OUT/d4.json" "$OUT/d4.ndjson" "hf://yahma/alpaca-cleaned" "qa" 8000
ingest "$OUT/d4.ndjson" "alpaca-cleaned"

say "=== 5/10 BAAI/Infinity-Instruct (EN 5000) ==="
hf_dl "BAAI/Infinity-Instruct" "7M.jsonl" "$OUT/d5.jsonl"
[ "$(wc -c < "$OUT/d5.jsonl" 2>/dev/null || echo 0)" -lt 100 ] && hf_dl "BAAI/Infinity-Instruct" "Infinity-Instruct-7M.jsonl" "$OUT/d5.jsonl"
hf_convert "$OUT/d5.jsonl" "$OUT/d5.ndjson" "hf://BAAI/Infinity-Instruct" "qa" 5000
ingest "$OUT/d5.ndjson" "infinity-instruct"

say "=== 6/10 garage-bAInd/Open-Platypus (EN 5000) ==="
hf_dl "garage-bAInd/Open-Platypus" "Open-Platypus.jsonl" "$OUT/d6.jsonl" 2>/dev/null
hf_convert "$OUT/d6.jsonl" "$OUT/d6.ndjson" "hf://garage-bAInd/Open-Platypus" "qa" 5000
ingest "$OUT/d6.ndjson" "platypus"

say "=== 7/10 microsoft/orca-math-word-problems (MATH 5000) ==="
hf_dl "microsoft/orca-math-word-problems-200k" "Orca-Math-word-problems-200k.json" "$OUT/d7.json"
hf_convert "$OUT/d7.json" "$OUT/d7.ndjson" "hf://microsoft/orca-math" "math" 5000
ingest "$OUT/d7.ndjson" "orca-math"

say "=== 8/10 codefuse-ai/CodeExercise-Python-27k (CODE 5000) ==="
hf_dl "codefuse-ai/CodeExercise-Python-27k" "CodeExercise-Python-27k.jsonl" "$OUT/d8.jsonl" 2>/dev/null
hf_convert "$OUT/d8.jsonl" "$OUT/d8.ndjson" "hf://codefuse-ai/CodeExercise-Python-27k" "code" 5000
ingest "$OUT/d8.ndjson" "codeexercise-python"

say "=== 9/10 HuggingFaceH4/ultrachat_200k (EN 5000) ==="
hf_dl "HuggingFaceH4/ultrachat_200k" "data/train_sft-00000-of-00001.parquet" "$OUT/d9.parquet" 2>/dev/null
# parquet needs pyarrow — install if missing
python3 -c "import pyarrow" 2>/dev/null || pip3 install -q pyarrow 2>/dev/null || true
hf_convert "$OUT/d9.parquet" "$OUT/d9.ndjson" "hf://HuggingFaceH4/ultrachat_200k" "qa" 5000
ingest "$OUT/d9.ndjson" "ultrachat"

say "=== 10/10 fr-gouv/etalab-ia (FR 3000) ==="
hf_dl "etalab-ia/culturax" "fr/culturax_fr_2019-2023_00000.jsonl" "$OUT/d10.jsonl" 2>/dev/null
hf_convert "$OUT/d10.jsonl" "$OUT/d10.ndjson" "hf://etalab-ia/culturax-fr" "text-fr" 3000
ingest "$OUT/d10.ndjson" "culturax-fr"

say ""
say "=== TOTAL training_data ==="
psql -h 127.0.0.1 -U gnuai -d gnuai -tAc "SELECT count(*) FROM training_data"
say "=== BY SOURCE ==="
psql -h 127.0.0.1 -U gnuai -d gnuai -c "SELECT left(source_url, 60) AS src, count(*) FROM training_data GROUP BY 1 ORDER BY 2 DESC LIMIT 15"
say "ALL_HF_LOADED"
