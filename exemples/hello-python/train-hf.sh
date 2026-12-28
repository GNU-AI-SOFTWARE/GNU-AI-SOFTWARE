#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
#
# train-hf.sh — entraîne un modèle GNU AI (.nn) sur PLUSIEURS sources
# HuggingFace différentes, puis le charge sur /llm1 :
#
#   1. code Python      : hf://datasets/iamtarun/python_code_instructions_18k_alpaca
#   2. général anglais  : hf://datasets/llamafactory/tiny-supervised-dataset
#   3. français         : hf://datasets/kloodia/alpaca_french
#
# Chaque source est téléchargée en NDJSON (source_url/content/checksum),
# ingérée dans /db (table training_data, dédupliquée par SHA-256), puis
# un seul modèle est entraîné sur l'ensemble fusionné.
#
# Usage (hôte avec PostgreSQL GNU AI disponible) :
#   sh train-hf.sh                     # 3 sources, 100 epochs
#   EPOCHS=300 MODEL_OUT=/tmp/m.nn sh train-hf.sh
#
# Reprend scripts/train-from-hf.sh (download-python / download /
# download-fr / ingest / train / load) — voir son en-tête pour le détail.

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

# --- 1. Trois sources HuggingFace différentes -------------------------------
# (reprise : un fichier déjà présent dans $WORK n'est pas retéléchargé)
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

# --- 2. Fusion + ingestion dans /db ------------------------------------------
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
