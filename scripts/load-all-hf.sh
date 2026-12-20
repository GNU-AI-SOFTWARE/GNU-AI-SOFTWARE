#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
#
# load-all-hf.sh — download ALL available HuggingFace training datasets
# and ingest them into /db (PostgreSQL training_data table).
#
# Run IN THE VM (has network + python3):
#   sh /root/GNU-AI/GNU-AI-SOFTWARE/scripts/load-all-hf.sh
#
# Datasets loaded (instruction-tuning + code + French + general QA):
#   1. llamafactory/tiny-supervised-dataset  (300 EN)
#   2. kloodia/alpaca_french                 (52k FR, sample 5000)
#   3. iamtarun/python_code_instructions_18k_alpaca (18k code, sample 5000)
#   4. Alpaca (cleaned)                      (52k EN, sample 5000)
#   5. databricks/dolly-15k                   (15k EN, sample 3000)
#   6. Open-Orca / FLAN                      (sample 3000)
#   7. french book summaries / wiki FR        (sample 2000)
#   8. codeparrot/github-code               (sample 3000, python only)

set -u
DB_CONNINFO="dbname=gnuai host=127.0.0.1 user=gnuai password=gnuai"
export DB_CONNINFO
export PATH=/usr/lib/postgresql/19/bin:$PATH

OUT=/root/GNU-AI/hf-data
mkdir -p "$OUT"

say() { printf '%s\n' "$*"; }

# Ingest one NDJSON file into training_data via psql COPY
ingest() {
    f="$1"; src="$2"
    [ -s "$f" ] || { say "  SKIP $src (empty)"; return; }
    n=$(wc -l < "$f")
    say "  ingest $src: $n rows"
    psql -h 127.0.0.1 -U gnuai -d gnuai << SQL 2>&1 | grep -v NOTICE
BEGIN;
CREATE TEMP TABLE tmp_ingest (like training_data including defaults) ON COMMIT DROP;
\copy tmp_ingest (source, kind, input, output, metadata) FROM '$f' WITH (FORMAT csv, QUOTE '"', DELIMITER E'\t')
INSERT INTO training_data (source, kind, input, output, metadata, checksum)
SELECT source, kind, input, output, metadata,
       encode(digest(coalesce(input,'') || coalesce(output,''), 'sha256'), 'hex')
FROM tmp_ingest
ON CONFLICT (checksum) DO NOTHING;
COMMIT;
SQL
}

# Download a HF dataset via the datasets-server API (rows endpoint) and
# convert to NDJSON for ingest.  Usage: hf_fetch <dataset> <config> <split> <limit> <outfile> <kind>
hf_fetch() {
    ds="$1"; cfg="$2"; split="$3"; limit="$4"; out="$5"; kind="$6"
    say "→ $ds ($cfg/$split, max $limit)"
    python3 - "$ds" "$cfg" "$split" "$limit" "$out" "$kind" << 'PYEOF'
import json, sys, urllib.request, urllib.parse
ds, cfg, split, limit, out, kind = sys.argv[1:7]
limit = int(limit)
base = f"https://datasets-server.huggingface.co/rows?dataset={urllib.parse.quote(ds, safe='')}"
if cfg and cfg != "default":
    base += f"&config={urllib.parse.quote(cfg, safe='')}"
base += f"&split={urllib.parse.quote(split, safe='')}&offset=0&length=100"
n = 0
with open(out, "w") as f:
    off = 0
    while n < limit:
        url = base.replace(f"offset=0", f"offset={off}")
        try:
            data = json.load(urllib.request.urlopen(url, timeout=30))
        except Exception as e:
            print(f"  fetch error at offset {off}: {e}", file=sys.stderr)
            break
        rows = data.get("rows", [])
        if not rows:
            break
        for r in rows:
            if n >= limit:
                break
            feat = r.get("row", {})
            # Extract input/output from common column names
            inp = feat.get("instruction") or feat.get("question") or feat.get("input") or feat.get("prompt") or feat.get("text") or ""
            outp = feat.get("output") or feat.get("answer") or feat.get("response") or feat.get("code") or feat.get("content") or ""
            if isinstance(inp, list):
                # chat format: list of {role, content}
                q = " ".join(m.get("content","") for m in inp if m.get("role") in ("user","human"))
                a = " ".join(m.get("content","") for m in inp if m.get("role") in ("assistant","gpt"))
                inp, outp = q, a
            if not inp and not outp:
                continue
            rec = {"source": f"hf://{ds}", "kind": kind,
                   "input": str(inp)[:4000], "output": str(outp)[:4000],
                   "metadata": json.dumps({"row_index": r.get("row_idx", n)})}
            f.write(json.dumps(rec, ensure_ascii=False) + "\n")
            n += 1
        off += len(rows)
print(f"  {n} rows -> {out}", file=sys.stderr)
PYEOF
}

say "=== 1/8 llamafactory/tiny-supervised-dataset (EN, 300) ==="
hf_fetch "llamafactory/tiny-supervised-dataset" "default" "train" 300 "$OUT/en-tiny.ndjson" "qa"
ingest "$OUT/en-tiny.ndjson" "tiny-supervised"

say "=== 2/8 kloodia/alpaca_french (FR, 5000) ==="
hf_fetch "kloodia/alpaca_french" "default" "train" 5000 "$OUT/fr-alpaca.ndjson" "qa-fr"
ingest "$OUT/fr-alpaca.ndjson" "alpaca_french"

say "=== 3/8 iamtarun/python_code_instructions (code, 5000) ==="
hf_fetch "iamtarun/python_code_instructions_18k_alpaca" "default" "train" 5000 "$OUT/py-code.ndjson" "code"
ingest "$OUT/py-code.ndjson" "python_code"

say "=== 4/8 yahma/alpaca-cleaned (EN, 5000) ==="
hf_fetch "yahma/alpaca-cleaned" "default" "train" 5000 "$OUT/en-alpaca.ndjson" "qa"
ingest "$OUT/en-alpaca.ndjson" "alpaca-cleaned"

say "=== 5/8 databricks/dolly-15k (EN, 3000) ==="
hf_fetch "databricks/dolly-15k" "default" "train" 3000 "$OUT/en-dolly.ndjson" "qa"
ingest "$OUT/en-dolly.ndjson" "dolly"

say "=== 6/8 Open-Orca/OpenOrca (EN, 3000) ==="
hf_fetch "Open-Orca/OpenOrca" "default" "train" 3000 "$OUT/en-openorca.ndjson" "qa"
ingest "$OUT/en-openorca.ndjson" "openorca"

say "=== 7/8 sentence-transformers/wikipedia FR (FR, 2000) ==="
hf_fetch "sentence-transformers/wikipedia2vec" "fr" "train" 2000 "$OUT/fr-wiki.ndjson" "text-fr"
ingest "$OUT/fr-wiki.ndjson" "wiki-fr"

say "=== 8/8 codeparrot/github-code (python, 3000) ==="
hf_fetch "codeparrot/github-code" "Python" "train" 3000 "$OUT/py-github.ndjson" "code"
ingest "$OUT/py-github.ndjson" "github-code-py"

say ""
say "=== TOTAL ==="
psql -h 127.0.0.1 -U gnuai -d gnuai -tAc "SELECT count(*) FROM training_data"
psql -h 127.0.0.1 -U gnuai -d gnuai -tAc "SELECT source, count(*) FROM training_data GROUP BY source ORDER BY 2 DESC"
say "ALL_HF_LOADED"
