#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
#
# hello-python.sh — EXEMPLE d'APPEL CONDITIONNEL sur /orchestrate :
# écrire un "hello world" en Python avec GNU AI, avec entraînement
# préalable sur différentes sources HuggingFace quand aucun modèle
# entraîné n'est disponible.
#
# Chaque étape est UNE commande JSON écrite sur le nœud, UNE ligne
# JSON lue en retour (le protocole scriptable de GNU AI) :
#
#   1. {"command": "status"}                -> la flotte répond ?
#   2. SI un modèle .nn est donné/trouvé   -> charger le modèle sur /llm1
#      SINON                                 -> branche entraînement :
#                                             lancer train-hf.sh (3 sources
#                                             HuggingFace), puis re-run
#   3. run : vecteur du prompt "hello world python" soumis à la flotte
#   4. {"command": "result"}                -> la réponse du run
#
# Usage:
#   # mode vérification (tout host POSIX, sans Hurd ni PostgreSQL) :
#   sh hello-python.sh /chemin/orchestrator-translator [model.nn]
#
#   # mode Hurd (translator monté) :
#   sh hello-python.sh /orchestrate [model.nn]
#
# Variables d'environnement : PROMPT (défaut "ecris un hello world en python"),
# TOPOLOGY (défaut "10,20,5"), N_IN (défaut 10).

set -u

HERE=$(cd "$(dirname "$0")" && pwd)
NODE="${1:-/orchestrate}"
MODEL="${2:-}"
PROMPT="${PROMPT:-ecris un hello world en python}"
TOPOLOGY="${TOPOLOGY:-10,20,5}"
N_IN="${N_IN:-10}"

say() { printf '%s\n' "$*"; }

# --- Le transport : binaire de vérification (stdio) ou nœud /orchestrate ---
# Un binaire exécutable en argument 1 = mode vérification (host POSIX) :
# une ligne JSON sur stdin, une ligne JSON sur stdout — le même moteur.
if [ -x "$NODE" ]; then
    MODE=repl
    ORC_BIN="$NODE"
    WORK=$(mktemp -d)
    trap 'rm -rf "$WORK"' EXIT INT TERM
    : > "$WORK/llm1.in"
    printf 'Output:\n[0]: 0.9\n' > "$WORK/llm1.out"
    orc() {  # orc '{"command": ...}' -> une ligne de réponse
        printf '%s\n' "$1" | "$ORC_BIN" --instances "dir:$WORK" --storage mem 2>/dev/null
    }
else
    MODE=node
    orc() {  # orc '{"command": ...}' -> écrit sur le nœud, lit la réponse
        printf '%s\n' "$1" > "$NODE"
        cat "$NODE"
    }
fi

# --- 1. Appel conditionnel n°1 : la flotte répond-elle ? -------------------
R=$(orc '{"command": "status"}')
case "$R" in
    *'"run_id"'*|*'"instances"'*)
        say "[1] status OK — flotte en ligne : $R" ;;
    '{"invalid"'*|*)
        say "[1] status invalide ($R) — on continue quand même en mode run" ;;
esac

# --- 2. Appel conditionnel n°2 : modèle entraîné disponible ? ------------
# En mode nœud Hurd, le modèle se charge sur /llm1 par une commande texte.
# En mode vérification, le run fonctionne sans modèle (forward du vecteur).
NEED_TRAIN=0
if [ -n "$MODEL" ] && [ -f "$MODEL" ]; then
    say "[2] modèle trouvé : $MODEL — chargement sur /llm1"
    if [ "$MODE" = node ]; then
        printf 'load %s\n' "$MODEL" > /llm1
    fi
elif [ -z "$MODEL" ]; then
    NEED_TRAIN=1
    say "[2] aucun modèle fourni — branche conditionnelle : entraînement HuggingFace"
fi

if [ "$NEED_TRAIN" = 1 ]; then
    say "    -> sh $HERE/train-hf.sh   (3 sources HuggingFace, voir README)"
    if [ "${HELLO_AUTO_TRAIN:-0}" = 1 ]; then
        sh "$HERE/train-hf.sh" || say "    (entraînement échoué — run quand même en mode non entraîné)"
    fi
fi

# --- 3. Le run "hello world python" : vecteur du prompt ---------------------
VEC=$(python3 "$HERE/prompt2vec.py" "$PROMPT" "$N_IN")
say "[3] prompt : \"$PROMPT\""
say "    vecteur ($N_IN) : $VEC"
RUN_CMD="{\"instances\": 1, \"topologies\": [\"$TOPOLOGY\"], \"input\": $VEC, \"aggregate\": \"mean\"}"

# --- 4. Lecture conditionnelle du résultat ----------------------------------
# Sur le nœud monté (/orchestrate), l'état persiste entre les écritures :
# run puis result sont deux appels séparés.  En mode vérification (binaire
# stdio), chaque processus est neuf : run + result partent dans la MÊME
# session, en deux lignes du même pipe.
if [ "$MODE" = repl ]; then
    R=$(printf '%s\n%s\n' "$RUN_CMD" '{"command": "result"}' \
        | "$ORC_BIN" --instances "dir:$WORK" --storage mem 2>/dev/null)
    SUBMIT=$(printf '%s\n' "$R" | sed -n '1p')
    RESULT=$(printf '%s\n' "$R" | sed -n '2p')
else
    SUBMIT=$(orc "$RUN_CMD")
    RESULT=$(orc '{"command": "result"}')
fi
say "    run soumis : $SUBMIT"
case "$RESULT" in
    *'"state": "done"'*|*'"output"'*)
        say "[4] résultat du run : $RESULT" ;;
    *)
        say "[4] run non terminé ou invalide : $RESULT" ;;
esac

say "[fin] exemple terminé — chaque appel était une ligne JSON -> une ligne JSON."
