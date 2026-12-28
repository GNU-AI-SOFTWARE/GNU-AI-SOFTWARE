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
#
# French dataset (kloodia/alpaca_french, 51972 records, 25 MB — sample 2000):
#   sh scripts/train-from-hf.sh download-fr /tmp/training-fr.ndjson
#   # then in VM: ingest + train as above
#
# Python code dataset (iamtarun/python_code_instructions_18k_alpaca, 18612
# records via datasets-server API — parquet not needed, sample 3000):
#   sh scripts/train-from-hf.sh download-python /tmp/training-python.ndjson

set -u

HF_DATASET=${HF_DATASET:-llamafactory/tiny-supervised-dataset}
HF_FILE=${HF_FILE:-train.json}
# Required from the environment (never a default carrying a password,
# and never passed on a command line).  The password= part, if any,
# is moved into the PGPASSWORD env var below and stripped from the
# conninfo handed to psql, so it never lands in any argv.
DB_CONNINFO=${DB_CONNINFO:-}
# Trainer shipped in the sibling inference-translator repo of the org
# (overridable via the environment, e.g. on the Hurd VM).
HERE_SCRIPT=$(cd "$(dirname "$0")" && pwd)
TRAINER=${TRAINER:-"$HERE_SCRIPT/../../inference-translator/scripts/train-from-db.py"}

say() { printf '%s\n' "$*"; }
ok()  { say "  ✅ $*"; }
ko()  { say "  ❌ $*"; }

# Split DB_CONNINFO into a password-free conninfo (safe for argv) and
# PGPASSWORD (env).  Refuse to run without a conninfo.
setup_db() {
    [ -n "$DB_CONNINFO" ] || {
        ko "DB_CONNINFO is not set (export DB_CONNINFO='dbname=... host=... user=... [password=...]')"
        exit 1
    }
    export PGPASSWORD=$(printf '%s\n' "$DB_CONNINFO" | sed -n 's/.*\(^\|[[:space:]]\)password=\([^ ]*\).*/\2/p')
    DB_CONNINFO=$(printf '%s\n' "$DB_CONNINFO" | sed 's/\(^\|[[:space:]]\)password=[^ ]*//g')
}

# private scratch file, mode 0600, cleaned up on exit
TMPFILES=""
cleanup() { for f in $TMPFILES; do rm -f "$f"; done; }
trap cleanup EXIT
mkpriv() {  # mkpriv <prefix> -> path of a 0600 mktemp file
    f=$(mktemp "/tmp/$1.XXXXXX") || exit 1
    chmod 600 "$f"
    TMPFILES="$TMPFILES $f"
    printf '%s' "$f"
}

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
    setup_db
    TSV=$(mkpriv training-tsv)
    say "Converting NDJSON to TSV..."
    python3 - "$ndjson" "$TSV" << 'PYEOF'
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
    # COPY reads the TSV server-side; tell the server where it lives via
    # a session variable-free path: the file is in the private scratch
    # dir, so embed its path in the SQL on stdin (not in argv).
    psql "$DB_CONNINFO" <<SQL
DELETE FROM training_data WHERE source_url LIKE 'hf://datasets/%';
COPY training_data (source_url, content, checksum) FROM '$TSV' WITH (FORMAT text);
SELECT COUNT(*) AS total FROM training_data;
SQL
    ok "ingested"
}

cmd_train() {
    epochs=100; out=${MODEL_OUT:-/tmp/model-hf.nn}
    while [ $# -gt 0 ]; do
        case "$1" in
            --epochs) epochs=$2; shift 2 ;;
            --out) out=$2; shift 2 ;;
            *) shift ;;
        esac
    done
    setup_db
    say "Training ($epochs epochs)..."
    # The trainer reads the most recent records first: export them to a
    # private 0600 cache (mktemp, not a fixed /tmp name) so freshly
    # ingested rows (hf://...) are actually trained on.
    cache=$(mkpriv training-cache.ndjson)
    psql "$DB_CONNINFO" -tA -c \
        "select row_to_json(t) from training_data t order by id desc limit 50000" \
        > "$cache" 2>/dev/null
    python3 "$TRAINER" --cache "$cache" \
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

cmd_download_fr() {
    out=$1
    say "Downloading hf://datasets/kloodia/alpaca_french (French Alpaca, sampling 2000)..."
    tmp=$(mktemp -d)
    curl -sL --max-time 180 --retry 2 -o "$tmp/raw.jsonl" \
        "https://huggingface.co/datasets/kloodia/alpaca_french/resolve/main/alpaca_french.jsonl" || {
        ko "download failed"; exit 1; }
    python3 - "$tmp/raw.jsonl" "$out" << 'PYEOF'
import json, hashlib, random, sys
raw, out = sys.argv[1:3]
lines = open(raw).readlines()
random.seed(42)
sample = random.sample(lines, min(2000, len(lines)))
n = 0
with open(out, 'w') as f:
    for i, line in enumerate(sample):
        r = json.loads(line)
        inp = r.get('INSTRUCTION', '').replace('\\n', '\n').strip()
        outp = r.get('RESPONSE', '').replace('\\n', '\n').strip()
        text = f"human: {inp}\ngpt: {outp}"
        ck = hashlib.sha256(text.encode()).hexdigest()
        f.write(json.dumps({
            'source_url': f'hf://datasets/kloodia/alpaca_french/alpaca_french.jsonl#{i}',
            'content': text, 'checksum': ck
        }, ensure_ascii=False) + '\n')
        n += 1
print(f'{n} French records -> {out}', file=sys.stderr)
PYEOF
    rm -rf "$tmp"
    ok "$out ready"
}

cmd_download_python() {
    out=$1
    target=${2:-3000}
    say "Fetching iamtarun/python_code_instructions_18k_alpaca via datasets-server API ($target records)..."
    python3 - "$out" "$target" << 'PYEOF'
import json, hashlib, sys, urllib.request, time
out, target = sys.argv[1], int(sys.argv[2])
rows = []
offset = 0
while len(rows) < target:
    url = (f"https://datasets-server.huggingface.co/rows?"
           f"dataset=iamtarun%2Fpython_code_instructions_18k_alpaca"
           f"&config=default&split=train&offset={offset}&length=100")
    try:
        with urllib.request.urlopen(url, timeout=30) as r:
            d = json.load(r)
        batch = d.get('rows', [])
        if not batch: break
        rows.extend(batch)
        offset += len(batch)
    except Exception as e:
        print(f'  retry at {offset}: {e}', file=sys.stderr)
        time.sleep(2)
n = 0
with open(out, 'w') as f:
    for i, r in enumerate(rows):
        row = r['row']
        inp = row.get('instruction', '')
        if row.get('input'):
            inp += '\n' + row['input']
        text = f"human: {inp}\ngpt: {row.get('output', '')}"
        ck = hashlib.sha256(text.encode()).hexdigest()
        f.write(json.dumps({
            'source_url': f'hf://datasets/iamtarun/python_code_instructions_18k_alpaca/train#{i}',
            'content': text, 'checksum': ck
        }, ensure_ascii=False) + '\n')
        n += 1
print(f'{n} Python records -> {out}', file=sys.stderr)
PYEOF
    ok "$out ready"
}

case "${1:-}" in
    download)      shift; cmd_download "$@" ;;
    download-fr)   shift; cmd_download_fr "$@" ;;
    download-python) shift; cmd_download_python "$@" ;;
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
