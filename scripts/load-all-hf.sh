#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
#
# load-all-hf.sh v2 — download HF datasets via direct resolve URLs
# (huggingface.co/datasets/<ds>/resolve/main/<file>) and ingest into /db.

set -u
DB_CONNINFO="dbname=gnuai host=127.0.0.1 user=gnuai password=gnuai"
export DB_CONNINFO
export PATH=/usr/lib/postgresql/19/bin:$PATH

OUT=/root/GNU-AI/hf-data
mkdir -p "$OUT"
say() { printf '%s\n' "$*"; }

# Download a raw file from HF
# Usage: hf_dl <dataset> <file> <dest>
hf_dl() {
    ds="$1"; file="$2"; dest="$3"
    url="https://huggingface.co/datasets/$ds/resolve/main/$file"
    say "→ GET $url"
    curl -sL --max-time 120 -o "$dest" "$url" 2>&1
    ls -la "$dest" 2>/dev/null | awk '{print "  " $5 " bytes"}'
}

# Convert a JSON/JSONL/parquet dataset file to NDJSON for ingest
# Usage: hf_convert <srcfile> <outfile> <source-tag> <kind> <maxrows>
hf_convert() {
    src="$1"; out="$2"; tag="$3"; kind="$4"; max="$5"
    python3 - "$src" "$out" "$tag" "$kind" "$max" << 'PYEOF'
import json, sys, os
src, out, tag, kind, maxr = sys.argv[1:6]
maxr = int(maxr)
n = 0
def emit(f, inp, outp, meta=""):
    global n
    if n >= maxr or not (inp or outp):
        return False
    rec = {"source": tag, "kind": kind, "input": str(inp)[:4000],
           "output": str(outp)[:4000], "metadata": meta[:1000]}
    f.write(json.dumps(rec, ensure_ascii=False) + "\n")
    n += 1
    return True

with open(out, "w") as f:
    if src.endswith(".jsonl"):
        for line in open(src, encoding="utf-8", errors="replace"):
            if n >= maxr: break
            try: r = json.loads(line)
            except: continue
            inp = r.get("instruction") or r.get("question") or r.get("input") or r.get("prompt") or r.get("text") or ""
            outp = r.get("output") or r.get("answer") or r.get("response") or r.get("code") or r.get("content") or ""
            if isinstance(inp, list):
                q = " ".join(m.get("content","") for m in inp if m.get("role") in ("user","human"))
                a = " ".join(m.get("content","") for m in inp if m.get("role") in ("assistant","gpt"))
                inp, outp = q, a
            if isinstance(r.get("messages"), list):
                msgs = r["messages"]
                q = " ".join(m.get("content","") for m in msgs if m.get("role") in ("user","human"))
                a = " ".join(m.get("content","") for m in msgs if m.get("role") in ("assistant","gpt"))
                inp, outp = q or inp, a or outp
            emit(f, inp, outp, json.dumps({k:v for k,v in r.items() if k not in ("instruction","output","question","answer","messages")})[:500])
    elif src.endswith(".json"):
        try:
            data = json.load(open(src, encoding="utf-8", errors="replace"))
        except:
            # maybe JSON array on multiple lines
            data = [json.loads(l) for l in open(src, encoding="utf-8", errors="replace") if l.strip().startswith("{")]
        if isinstance(data, dict):
            data = data.get("data") or data.get("rows") or list(data.values())[0] if data else []
        if not isinstance(data, list):
            data = [data]
        for r in data:
            if n >= maxr: break
            if not isinstance(r, dict): continue
            inp = r.get("instruction") or r.get("question") or r.get("input") or r.get("prompt") or r.get("text") or r.get("context") or ""
            outp = r.get("output") or r.get("answer") or r.get("response") or r.get("code") or r.get("content") or r.get("summary") or ""
            if isinstance(r.get("messages"), list):
                msgs = r["messages"]
                q = " ".join(m.get("content","") for m in msgs if m.get("role") in ("user","human"))
                a = " ".join(m.get("content","") for m in msgs if m.get("role") in ("assistant","gpt"))
                inp, outp = q or inp, a or outp
            # Alpaca format: instruction + input + output
            if r.get("instruction") and r.get("output"):
                inp = (r.get("instruction","") + " " + r.get("input","")).strip()
                outp = r.get("output","")
            emit(f, inp, outp)
    elif src.endswith(".parquet"):
        # Try pyarrow if available
        try:
            import pyarrow.parquet as pq
            t = pq.read_table(src)
            cols = t.column_names
            for batch in t.to_batches(max_chunksize=500):
                if n >= maxr: break
                d = batch.to_pylist()
                for r in d:
                    if n >= maxr: break
                    inp = r.get("instruction") or r.get("question") or r.get("input") or r.get("prompt") or r.get("text") or ""
                    outp = r.get("output") or r.get("answer") or r.get("response") or r.get("code") or r.get("content") or ""
                    emit(f, inp, outp)
        except ImportError:
            print("  pyarrow not available, skip parquet", file=sys.stderr)
print(f"  {n} rows -> {out}", file=sys.stderr)
PYEOF
}

# Ingest NDJSON into training_data
ingest() {
    f="$1"; tag="$2"
    [ -s "$f" ] || { say "  SKIP $tag (empty)"; return; }
    n=$(wc -l < "$f" 2>/dev/null || echo 0)
    say "  ingest $tag: $n rows"
    # Convert NDJSON to TSV for COPY (tab-separated, quoted)
    python3 - "$f" "$f.tsv" << 'PYEOF'
import json, sys
src, dst = sys.argv[1], sys.argv[2]
with open(dst, "w") as f:
    for line in open(src, encoding="utf-8", errors="replace"):
        try:
            r = json.loads(line)
            cols = [str(r.get(k, "")).replace("\t"," ").replace("\n"," ").replace("\r"," ") for k in ("source","kind","input","output","metadata")]
            f.write("\t".join(cols) + "\n")
        except: pass
PYEOF
    psql -h 127.0.0.1 -U gnuai -d gnuai 2>&1 << SQL | grep -v NOTICE
BEGIN;
CREATE TEMP TABLE tmp_ing (source text, kind text, input text, output text, metadata text) ON COMMIT DROP;
\copy tmp_ing FROM '$f.tsv'
INSERT INTO training_data (source, kind, input, output, metadata, checksum)
SELECT source, kind, input, output, metadata,
       encode(digest(coalesce(input,'') || coalesce(output,''), 'sha256'), 'hex')
FROM tmp_ing
ON CONFLICT (checksum) DO NOTHING;
COMMIT;
SQL
}

# ===== DATASETS =====

say "=== 1/10 llamafactory/tiny-supervised-dataset (EN 300) ==="
hf_dl "llamafactory/tiny-supervised-dataset" "train.json" "$OUT/d1.json"
hf_convert "$OUT/d1.json" "$OUT/d1.ndjson" "hf://llamafactory/tiny-supervised-dataset" "qa" 300
ingest "$OUT/d1.ndjson" "tiny-supervised"

say "=== 2/10 kloodia/alpaca_french (FR 5000) ==="
hf_dl "kloodia/alpaca_french" "alpaca_french.jsonl" "$OUT/d2.jsonl"
hf_convert "$OUT/d2.jsonl" "$OUT/d2.ndjson" "hf://kloodia/alpaca_french" "qa-fr" 5000
ingest "$OUT/d2.ndjson" "alpaca_french"

say "=== 3/10 iamtarun/python_code_instructions_18k (CODE 5000) ==="
hf_dl "iamtarun/python_code_instructions_18k_alpaca" "python_code_instructions_18k_alpaca.json" "$OUT/d3.json"
hf_convert "$OUT/d3.json" "$OUT/d3.ndjson" "hf://iamtarun/python_code_instructions_18k_alpaca" "code" 5000
ingest "$OUT/d3.ndjson" "python_code"

say "=== 4/10 yahma/alpaca-cleaned (EN 5000) ==="
hf_dl "yahma/alpaca-cleaned" "alpaca_data_cleaned.json" "$OUT/d4.json"
hf_convert "$OUT/d4.json" "$OUT/d4.ndjson" "hf://yahma/alpaca-cleaned" "qa" 5000
ingest "$OUT/d4.ndjson" "alpaca-cleaned"

say "=== 5/10 databricks/dolly-15k (EN 3000) ==="
hf_dl "databricks/dolly-15k" "dolly-15k.json" "$OUT/d5.json" 2>/dev/null
hf_dl "databricks/dolly-15k" "databricks-dolly-15k.json" "$OUT/d5.json"
hf_convert "$OUT/d5.json" "$OUT/d5.ndjson" "hf://databricks/dolly-15k" "qa" 3000
ingest "$OUT/d5.ndjson" "dolly"

say "=== 6/10 Open-Orca/OpenOrca (EN 3000) ==="
hf_dl "Open-Orca/OpenOrca" "OpenOrca.jsonl" "$OUT/d6.jsonl" 2>/dev/null
hf_dl "Open-Orca/OpenOrca" "1M.jsonl" "$OUT/d6.jsonl"
hf_convert "$OUT/d6.jsonl" "$OUT/d6.ndjson" "hf://Open-Orca/OpenOrca" "qa" 3000
ingest "$OUT/d6.ndjson" "openorca"

say "=== 7/10 bigscience/P3 / FLAN (EN 3000) ==="
hf_dl "bigscience/P3" "train.jsonl" "$OUT/d7.jsonl" 2>/dev/null
hf_convert "$OUT/d7.jsonl" "$OUT/d7.ndjson" "hf://bigscience/P3" "qa" 3000
ingest "$OUT/d7.ndjson" "P3"

say "=== 8/10 tatsu-lab/alpaca (EN 3000) ==="
hf_dl "tatsu-lab/alpaca" "data/train-00000-of-00001-a09b74b3ef9c3585.parquet" "$OUT/d8.parquet"
hf_convert "$OUT/d8.parquet" "$OUT/d8.ndjson" "hf://tatsu-lab/alpaca" "qa" 3000
ingest "$OUT/d8.ndjson" "alpaca-parquet"

say "=== 9/10 comunity/french-qa (FR 2000) ==="
hf_dl "pierreguillou/french-qa" "train.jsonl" "$OUT/d9.jsonl" 2>/dev/null
hf_convert "$OUT/d9.jsonl" "$OUT/d9.ndjson" "hf://french-qa" "qa-fr" 2000
ingest "$OUT/d9.ndjson" "french-qa"

say "=== 10/10 codeparrot/github-code-python (CODE 3000) ==="
hf_dl "codeparrot/github-code" "train-00000-of-00001.parquet" "$OUT/d10.parquet" 2>/dev/null
hf_convert "$OUT/d10.parquet" "$OUT/d10.ndjson" "hf://codeparrot/github-code" "code" 3000
ingest "$OUT/d10.ndjson" "github-code"

say ""
say "=== TOTAL training_data ==="
psql -h 127.0.0.1 -U gnuai -d gnuai -tAc "SELECT count(*) FROM training_data"
say "=== BY SOURCE ==="
psql -h 127.0.0.1 -U gnuai -d gnuai -c "SELECT source, kind, count(*) FROM training_data GROUP BY source, kind ORDER BY 3 DESC"
say "ALL_HF_LOADED"
