<!--
SPDX-License-Identifier: GPL-3.0-or-later
SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
-->

# Example — train on HuggingFace chemistry data, convert H2O into hydrogen

`train-h2o.scm` is a full **Scheme (R7RS)** training scenario in three acts:

1. **Data (HuggingFace)**: downloads `Bocklitz-Lab/ChemQuests`
   (`qa.jsonl`, 952 chemistry Q&A pairs from 151 publications), parses it
   **in pure Scheme** (mini JSONL reader), and appends a small dedicated
   knowledge set about the molecular conversion of water into hydrogen
   (electrolysis, `2 H2O -> 2 H2 + O2`, cathode/anode, energy storage).
2. **Ingest + train**: NDJSON → TSV → `COPY` into PostgreSQL `/db`
   (`training_data`), then a `.nn` model is trained from the freshest
   50 000 records (`train-from-db.py`).
3. **Inference**: the prompt *"convert H2O into hydrogen: give the
   balanced chemical equation and the products"* is vectorized and
   submitted as a Scheme S-expression, the answer is read back:

```scheme
(run #:instances 1 #:topologies ("10,20,5")
     #:input (0.0 0.1518 0.0253 0.3037 0.5189 0.0 0.0 0.0 0.0 0.0)
     #:aggregate mean)
(result)
```

## Usage

```console
$ guile -L ../hello-python train-h2o.scm -- \
    ../../orchestrator-translator/src/orchestrator-translator \
    --instances dir:/tmp/w --storage mem [--train]
# on Hurd, against the mounted node:
$ guile -L ../hello-python train-h2o.scm -- /orchestrate --train
```

Needs PostgreSQL (`DB_CONNINFO`, default `dbname=gnuai host=127.0.0.1
user=gnuai password=gnuai`) for the ingest/train act; the inference act
also runs in verification mode without it. `WORK` selects the scratch
directory (default `/tmp/h2o-work`); an already-downloaded
`chemquests-qa.jsonl` there is reused.

Verified end to end: `COPY 958` rows (952 HF chemistry + 6 H2O->H2),
20 epochs -> `model-h2o.nn` (mse ~0.024), run `{"run_id": 1, "state":
"done", "output": "[0.9]"}`.
