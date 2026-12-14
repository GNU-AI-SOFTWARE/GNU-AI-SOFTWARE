#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
#
# train-from-hf.sh — download a HuggingFace dataset, ingest it into the
# GNU AI PostgreSQL (/db), train a .nn model, and load it on /llm1.
#
# Usage (run on the HOST, then sync + run in the VM):
#
#   # 1. On host: download + convert
#   sh scripts/train-from-hf.sh download <hf-dataset> <hf-file> /tmp/training.ndjson
#
#   # 2. Copy to VM and ingest + train (in VM as root):
#   sh scripts/train-from-hf.sh ingest /root/GNU-AI/training.ndjson
#   sh scripts/train-from-hf.sh train --epochs 100 --out /root/GNU-AI/model-hf.nn
#   sh scripts/train-from-hf.sh load /root/GNU-AI/model-hf.nn
#
# Example with llamafactory/tiny-supervised-dataset (300 records, 136 KB):
#   sh scripts/train-from-hf.sh download \
#     llamafactory/tiny-supervised-dataset train.json /tmp/training.ndjson

set -u

HF_DATASET=${HF_DATASET:-llamafactory/tiny-supervised-dataset}
HF_FILE=${HF_FILE:-train.json}
DB_CONNINFO=${DB_CONNINFO:-dbname=gnuai host=127.0.0.1 user=gnuai password=gnuai}
TRAINER=/root/GNU-AI/inference-translator/scripts/train-from-db.py

say() { printf '%s\n' "$*"; }
ok()  { say "  ✅ $*"; }
ko()  { say "  ❌ $*"; }

cmd_download() {
    ds=$1; file=$2; out=$3
    say "Downloading hf://datasets/$ds/$file ..."
    tmp=$(mktemp -d)
    curl -sL --max-time 120 -o "$tmp/raw.json" \
        "https://huggingface.co/datasets/$ds/resolve/main/$file" || {
        ko "download failed"; exit 1; }
    python3 - "$tmp/raw.json" "$out" "$ds" "$file" << 'PYEOF'
import json, hashlib, sys
raw, out, ds, file = sys.argv[1:5]
d = json.load(open(raw))
if isinstance(d, dict) and 'rows' in d:
    d = [r['row'] for r in d['rows']]
n = 0
with open(out, 'w') as f:
    for i, r in enumerate(d):
        inp = r.get('instruction', r.get('question', r.get('input', '')))
        if r.get('input') and 'instruction' in r:
            inp += '\n' + r['input']
        outp = r.get('output', r.get('answer', r.get('response', '')))
        text = f"human: {inp}\ngpt: {outp}"
        ck = hashlib.sha256(text.encode()).hexdigest()
        f.write(json.dumps({
            'source_url': f'hf://datasets/{ds}/{file}#{i}',
            'content': text, 'checksum': ck
        }, ensure_ascii=False) + '\n')
        n += 1
print(f'{n} records -> {out}', file=sys.stderr)
PYEOF
    rm -rf "$tmp"
    ok "$out ready"
}

cmd_ingest() {
    ndjson=$1
    say "Converting NDJSON to TSV..."
    python3 - "$ndjson" /tmp/training.tsv << 'PYEOF'
import json, sys
def esc(s):
    return s.replace("\\", "\\\\").replace("\t", "\\t").replace("\n", "\\n").replace("\r", "\\r")
n = 0
with open(sys.argv[1]) as f, open(sys.argv[2], 'w') as o:
    for line in f:
        line = line.strip()
        if not line: continue
        r = json.loads(line)
        o.write(f"{esc(r['source_url'])}\t{esc(r['content'])}\t{r['checksum']}\n")
        n += 1
print(f'{n} records', file=sys.stderr)
PYEOF
    say "Ingesting into PostgreSQL..."
    PGPASSWORD=$(echo "$DB_CONNINFO" | sed -n 's/.*password=\([^ ]*\).*/\1/p') \
        psql "$DB_CONNINFO" << 'SQL'
DELETE FROM training_data WHERE source_url LIKE 'hf://datasets/%';
COPY training_data (source_url, content, checksum) FROM '/tmp/training.tsv' WITH (FORMAT text);
SELECT COUNT(*) AS total FROM training_data;
SQL
    ok "ingested"
}

cmd_train() {
    epochs=100; out=/root/GNU-AI/model-hf.nn
    while [ $# -gt 0 ]; do
        case "$1" in
            --epochs) epochs=$2; shift 2 ;;
            --out) out=$2; shift 2 ;;
            *) shift ;;
        esac
    done
    say "Training ($epochs epochs)..."
    python3 "$TRAINER" --db "$DB_CONNINFO" \
        --topology 10,20,5 --epochs "$epochs" --out "$out" 2>&1 | tail -5
    [ -f "$out" ] && ok "model: $out ($(wc -c < "$out") bytes)" || ko "no model produced"
}

cmd_load() {
    model=$1
    node=${2:-/llm1}
    say "Loading $model on $node..."
    echo "load $model" > "$node" 2>/dev/null
    ok "loaded (verify with: echo status > $node && cat $node)"
}

case "${1:-}" in
    download) shift; cmd_download "$@" ;;
    ingest)   shift; cmd_ingest "$@" ;;
    train)    shift; cmd_train "$@" ;;
    load)     shift; cmd_load "$@" ;;
    all)
        # Full pipeline: download on host, then scp + ingest + train + load in VM
        shift
        ndjson=${1:-/tmp/training.ndjson}
        cmd_download "$HF_DATASET" "$HF_FILE" "$ndjson"
        say "Copy to VM: scp -P 2222 $ndjson root@127.0.0.1:/root/GNU-AI/training.ndjson"
        ;;
    *)
        sed -n '3,20p' "$0"
        exit 1 ;;
esac
