#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
#
# hello-python.sh — EXAMPLE of a CONDITIONAL CALL on /orchestrate :
# write a "hello world" in Python with GNU AI, with prior training
# on different HuggingFace sources when no trained model
# is available.
#
# Each step is ONE JSON command written to the node, ONE line
# JSON read back (the scriptable protocol of GNU AI) :
#
#   1. {"command": "status"}                -> is the fleet answering ?
#   2. IF a .nn model is given/found     -> load the model on /llm1
#      ELSE                                  -> training branch :
#                                             run train-hf.sh (3 sources
#                                             HuggingFace), then re-run
#   3. run : vector of the "hello world python" prompt submitted to the fleet
#   4. {"command": "result"}                -> the run's answer
#
# Usage:
#   # verification mode (any POSIX host, without Hurd or PostgreSQL) :
#   sh hello-python.sh /path/orchestrator-translator [model.nn]
#
#   # Hurd mode (translator mounted) :
#   sh hello-python.sh /orchestrate [model.nn]
#
# Environment variables : PROMPT (default "ecris un hello world en python"),
# TOPOLOGY (default "10,20,5"), N_IN (default 10).

set -u

HERE=$(cd "$(dirname "$0")" && pwd)
NODE="${1:-/orchestrate}"
MODEL="${2:-}"
PROMPT="${PROMPT:-ecris un hello world en python}"
TOPOLOGY="${TOPOLOGY:-10,20,5}"
N_IN="${N_IN:-10}"

say() { printf '%s\n' "$*"; }

# --- The transport : verification binary (stdio) or /orchestrate node ---
# An executable binary as argument 1 = verification mode (POSIX host) :
# one JSON line on stdin, one JSON line on stdout — the same engine.
if [ -x "$NODE" ]; then
    MODE=repl
    ORC_BIN="$NODE"
    WORK=$(mktemp -d)
    trap 'rm -rf "$WORK"' EXIT INT TERM
    : > "$WORK/llm1.in"
    printf 'Output:\n[0]: 0.9\n' > "$WORK/llm1.out"
    orc() {  # orc '{"command": ...}' -> one response line
        printf '%s\n' "$1" | "$ORC_BIN" --instances "dir:$WORK" --storage mem 2>/dev/null
    }
else
    MODE=node
    orc() {  # orc '{"command": ...}' -> writes to the node, reads the answer
        printf '%s\n' "$1" > "$NODE"
        cat "$NODE"
    }
fi

# --- 1. Conditional call n°1 : is the fleet answering ? ---------------------
R=$(orc '{"command": "status"}')
case "$R" in
    *'"run_id"'*|*'"instances"'*)
        say "[1] status OK — flotte en ligne : $R" ;;
    '{"invalid"'*|*)
        say "[1] status invalide ($R) — on continue quand même en mode run" ;;
esac

# --- 2. Conditional call n°2 : trained model available ? ------------------
# In Hurd node mode, the model is loaded on /llm1 via a text command.
# In verification mode, the run works without a model (vector forward).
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

# --- 3. The "hello world python" run : prompt vector ----------------------
VEC=$(python3 "$HERE/prompt2vec.py" "$PROMPT" "$N_IN")
say "[3] prompt : \"$PROMPT\""
say "    vecteur ($N_IN) : $VEC"
RUN_CMD="{\"instances\": 1, \"topologies\": [\"$TOPOLOGY\"], \"input\": $VEC, \"aggregate\": \"mean\"}"

# --- 4. Conditional read of the result --------------------------------------
# On the mounted node (/orchestrate), the state persists between writes :
# run then result are two separate calls.  In verification mode (binary
# stdio), each process is new : run + result go in the SAME
# session, as two lines of the same pipe.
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
