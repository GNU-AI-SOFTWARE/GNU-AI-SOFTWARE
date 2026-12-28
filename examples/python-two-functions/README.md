<!--
SPDX-License-Identifier: GPL-3.0-or-later
SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
-->

# Example — train on HuggingFace, then make GNU AI write a Python script

`write-python.scm` is a complete **Scheme (R7RS)** scenario in two acts:

1. **ACT I — training** (`--train`, or automatically when no model
   exists yet): three HuggingFace sources are downloaded and merged
   (`iamtarun/python_code_instructions_18k_alpaca`,
   `llamafactory/tiny-supervised-dataset`, `kloodia/alpaca_french`),
   ingested into `/db` and trained into a `.nn` model — the whole
   orchestration written in Scheme (`for-each` over the sources,
   `system*` for the shell steps that need PostgreSQL, `cond` to skip
   training when a model is already present).
2. **ACT II — inference**: the prompt *"write a python script that
   defines two functions and calls them in main()"* is vectorized
   (byte histogram, same as `prompt2vec.py`) and submitted to GNU AI
   as a Scheme S-expression, then the answer is read back:

```scheme
(run #:instances 1 #:topologies ("10,20,5")
     #:input (0.0 0.19 0.0 0.19 0.61 0.0 0.0 0.0 0.0 0.0)
     #:aggregate mean)
(result)
```

## Usage

```console
# any POSIX host (verification binary, no Hurd/PostgreSQL needed for act II):
$ guile -L ../hello-python write-python.scm -- \
    ../../orchestrator-translator/src/orchestrator-translator \
    --instances dir:/tmp/w --storage mem [--train] [model.nn]

# on Hurd, against the mounted node:
$ guile -L ../hello-python write-python.scm -- /orchestrate --train
```

Output (verification mode, no model):

```
[train] training unavailable here (rc=...) — continuing untrained
[1] status : {"run_id": 0, "state": "idle", "nodes": 1, ...}
[2] no model — running untrained (verification mode)
[3] prompt : "write a python script that defines two functions and calls them in main()"
    vector : (0.0 0.1917808219178082 0.0 ...)
    run submitted: {"run_id": 1, "state": "done", "output": "[0.9]", ...}
[4] run result: {"run_id": 1, "state": "done", "output": "[0.9]", ...}
```

Requires the `gnuai` client module from `../hello-python/` (`-L ../hello-python`).
