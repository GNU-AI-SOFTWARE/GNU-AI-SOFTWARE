<!--
SPDX-License-Identifier: GPL-3.0-or-later
SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
-->

# Example — conditional call: « hello world » in Python

This example shows the **scriptable** protocol of GNU AI: each
call is **one JSON line written to the node, one JSON line read
back**, and the conditional logic lives in the calling script
(not in the translator).

## Scenario

Write a « hello world » in Python with GNU AI, **with prior training
on different HuggingFace sources** when no trained model
is available :

```
{"command": "status"}                     → is the fleet answering ?
   IF a .nn model is available            → load it on /llm1
   ELSE                                  → train-hf.sh (3 HF sources)
run {vector of the "hello world…" prompt}  → submitted to the fleet
{"command": "result"}                     → the run's answer
```

## Files

| File | Role |
|---|---|
| `hello-python.sh` | the **conditional call** example on `/orchestrate` (4 JSON commands) |
| `hello-python.scm` + `gnuai.scm` | **the same example in pure Scheme (R7RS)**: `cond`/`let`/`map` drive the calls, each command is an S-expression (`(run #:instances 1 … #:aggregate mean)`) |
| `train-hf.sh` | multi-source HuggingFace training → `.nn` model |
| `prompt2vec.py` | vectorizes the text prompt (byte histogram, like `scripts/make-training-cache.py`) |

## Calls in Scheme syntax

Any line starting with `(` is read as an **R7RS
S-expression** by `/orchestrate` and `/db`: same commands, same keywords as
JSON prefixed with `#:`, same bounds, same JSON answers :

```scheme
(status)
(spec #:name "lisp")
(run #:instances 1 #:topologies ("10,20,5") #:input (0.5 0.3)
     #:aggregate mean)
```

```console
$ guile -L . hello-python.scm -- ../../orchestrator-translator/src/orchestrator-translator
[1] status: {"run_id": 0, "state": "idle", ...}
[2] no model — training branch: sh train-hf.sh
[3] run submitted: {"run_id": 1, "state": "done", "output": "[0.9]", ...}
[4] run result: {"run_id": 1, "state": "done", ...}
```

## Usage

Verification mode (any POSIX host, without Hurd or PostgreSQL — the same
engine on standard streams) :

```console
$ sh hello-python.sh ../../orchestrator-translator/src/orchestrator-translator
[1] status OK — fleet online: {"run_id": 0, ...}
[2] no model provided — conditional branch: HuggingFace training
[3] prompt: "ecris un hello world en python"
    vector (10): [0.043, 0.087, ...]
    run submitted: {"run_id": 1, "state": "submitted"}
[4] run result: {"run_id": 1, "state": "done", "output": [...]}
```

With a trained model (multi-source HF training first) :

```console
$ sh train-hf.sh                                   # 3 HF sources → model-hello-python.nn
$ sh hello-python.sh /orchestrate model-hello-python.nn   # Hurd mode, mounted node
```

## The 3 HuggingFace sources of `train-hf.sh`

| Source | HF dataset | Content |
|---|---|---|
| python | `iamtarun/python_code_instructions_18k_alpaca` | instructions → Python code |
| general | `llamafactory/tiny-supervised-dataset` | varied EN instructions |
| french | `kloodia/alpaca_french` | FR instructions (Alpaca) |

Downloaded as NDJSON `{"source_url", "content", "checksum"}`, ingested
 into `/db` (`training_data`, deduplicated by SHA-256), then a
`.nn` model is trained on the merged set via `scripts/train-from-hf.sh`.

## Environment variables

`PROMPT` (default « ecris un hello world en python »), `TOPOLOGY`
(`10,20,5`), `N_IN` (10), `HELLO_AUTO_TRAIN=1` to automatically launch
`train-hf.sh` in the conditional branch,
`EPOCHS`, `MODEL_OUT`, `SAMPLE` for the training.
