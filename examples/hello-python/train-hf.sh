#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
#
# train-hf.sh — train a GNU AI model (.nn) on SEVERAL
# different HuggingFace sources, then load it on /llm1 :
#
#   1. Python code      : hf://datasets/iamtarun/python_code_instructions_18k_alpaca
#   2. general English  : hf://datasets/llamafactory/tiny-supervised-dataset
#   3. french           : hf://datasets/kloodia/alpaca_french
#
# Each source is downloaded as NDJSON (source_url/content/checksum),
# ingested into /db (table training_data, deduplicated by SHA-256), then
# a single model is trained on the merged set.
#
# Usage (host with PostgreSQL GNU AI available) :
#   sh train-hf.sh                     # 3 sources, 100 epochs
#   EPOCHS=300 MODEL_OUT=/tmp/m.nn sh train-hf.sh
#
# Reuses scripts/train-from-hf.sh (download-python / download /
# download-fr / ingest / train / load) — see its header for details.

set -u

HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPTS="$HERE/../../scripts"
TRAIN_FROM_HF="$SCRIPTS/train-from-hf.sh"

WORK="${WORK:-$(mktemp -d)}"
mkdir -p "$WORK"
MODEL_OUT="${MODEL_OUT:-$HERE/model-hello-python.nn}"
EPOCHS="${EPOCHS:-100}"
SAMPLE="${SAMPLE:-3000}"

say() { printf '%s\n' "$*"; }

[ -x "$TRAIN_FROM_HF" ] || { say "train-from-hf.sh introuvable: $TRAIN_FROM_HF"; exit 1; }
say "répertoire de travail : $WORK"

# --- 1. Three different HuggingFace sources -----------------------------------
# (resume : a file already present in $WORK is not re-downloaded)
say "[1/4] source python  : iamtarun/python_code_instructions_18k_alpaca"
[ -s "$WORK/python.ndjson" ] \
    && say "  déjà présent: $WORK/python.ndjson" \
    || sh "$TRAIN_FROM_HF" download-python "$WORK/python.ndjson" "$SAMPLE" || say "  (source python ignorée)"

say "[2/4] source général  : llamafactory/tiny-supervised-dataset"
[ -s "$WORK/general.ndjson" ] \
    && say "  déjà présent: $WORK/general.ndjson" \
    || sh "$TRAIN_FROM_HF" download llamafactory/tiny-supervised-dataset train.json "$WORK/general.ndjson" || say "  (source générale ignorée)"

say "[3/4] source français : kloodia/alpaca_french"
[ -s "$WORK/french.ndjson" ] \
    && say "  déjà présent: $WORK/french.ndjson" \
    || sh "$TRAIN_FROM_HF" download-fr "$WORK/french.ndjson" || say "  (source française ignorée)"

# --- 2. Merge + ingestion into /db ---------------------------------------------
cat "$WORK"/*.ndjson > "$WORK/all.ndjson" 2>/dev/null
N=$(wc -l < "$WORK/all.ndjson" 2>/dev/null || echo 0)
say "[4/4] $N paires fusionnées -> ingestion /db + entraînement ($EPOCHS epochs)"
if [ "$N" -gt 0 ]; then
    sh "$TRAIN_FROM_HF" ingest "$WORK/all.ndjson"
    sh "$TRAIN_FROM_HF" train --epochs "$EPOCHS" --out "$MODEL_OUT"
    if [ -f "$MODEL_OUT" ]; then
        say "modèle produit : $MODEL_OUT ($(wc -c < "$MODEL_OUT") octets)"
        say "chargement sur /llm1 : sh $TRAIN_FROM_HF load $MODEL_OUT"
    else
        say "AUCUN modèle produit — voir ci-dessus"
        exit 1
    fi
else
    say "aucune donnée téléchargée — abandon"
    exit 1
fi
