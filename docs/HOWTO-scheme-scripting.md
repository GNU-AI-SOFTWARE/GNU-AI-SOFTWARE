# HOWTO — Scripting GNU AI in Scheme (Lisp) and training the model

> SPDX-License-Identifier: GPL-3.0-or-later
>
> This guide explains how to drive GNU AI **entirely in Scheme (R7RS)**
> — the same syntax, the same control structures (`if`, `cond`,
> `let`, `map`, `quasiquote`…) and the same keywords as the JSON protocol,
> prefixed with the R7RS keyword marker `#:name` — and then how to **train**
> a `.nn` model from HuggingFace data.

---

## 1. The protocol in two lines

GNU AI is driven through **file nodes** (Hurd translators):

```
YOU WRITE an S-expression on the node  →  YOU READ BACK a JSON line

example:  (status)          →  {"run_id": 0, "state": "idle", ...}
           (run #:instances 1 #:topologies ("2,4,1") #:input (0.5 0.3) #:aggregate mean)
                              →  {"run_id": 1, "state": "done", "output": "[0.9]", ...}
```

- `/orchestrate`: orchestrator for the neuron fleet (`/llm1`, `/llm2`…).
- `/db`: database (PostgreSQL) — same commands plus `ingest`, `query`…

On any POSIX host (Linux, testing), the **verification binary**
speaks the same protocol on stdin/stdout — handy for tests:

```sh
printf '(status)\n' | ./orchestrator-translator --instances dir:/tmp/w --storage mem
```

## 2. Scheme syntax accepted by the C reader (`src/scheme.c`)

| Notation | Meaning |
|---|---|
| `(run #:input (0.5 0.3))` | list + R7RS keyword |
| `(:input (0.5 0.3))` | Common Lisp keyword also accepted |
| `'a`, `` `a ``, `,a`, `,@a`, `#'a` | reader macros quote/quasiquote/unquote |
| `(quote a)` | equivalent of `'a` |
| `#(1 2 3)` | vector |
| `#x1F #b101 #o17` | integers in base 16/2/8 |
| `3/4` | rational |
| `#\a` | character |
| `\|symbol with spaces\|` | symbol |
| `#t #f t nil` | booleans |
| `#\| block comment \|#` (nestable) | comment |

Any line starting with `(`, `'`, `` ` `` or `#|` is read as an
S-expression ; otherwise it is plain JSON.

## 3. Commands available on `/orchestrate`

```scheme
(status)                                  ; fleet state
(spec "common-lisp")                      ; embedded ANSI CL spec (CLHS, packages, CLOS)
(agents)                                  ; registry of the 72 agents
(run #:instances 1 #:topologies ("10,20,5")
     #:input (0.0 0.17 0.0 ...)           ; input vector (vectorized prompt)
     #:aggregate mean)                    ; aggregation strategy
(result)                                  ; result of the last run
```

## 4. The `gnuai.scm` Scheme client (transport)

```scheme
(use-modules (gnuai))                     ; -L . to find it
(gnuai-open "/orchestrate")               ; mounted node (Hurd)
;; or, on a test host: binary + options in a pipe
;; (gnuai-open "/path/orchestrator-translator --instances dir:/tmp/w --storage mem")
(gnuai 'status)                           ; => "{\"run_id\": 0, ...}"
(gnuai '(run #:instances 1 #:topologies ("10,20,5")
             #:input (0.5 0.3) #:aggregate mean))
(gnuai 'result)
(gnuai-close)
```

Two transports:
- **mounted node** (`/orchestrate`): the file is opened `r+` ; reading
  does not block, the client does `seek 0` + poll (10 s max) until the answer ;
- **verification binary** (pipe): blocking `read-line`, line buffer.

## 5. Complete example — conditional Python hello world

`examples/hello-python/hello-python.scm` (Delannoy-style comments) :

```sh
# On the Hurd VM (mounted node) :
guile --no-auto-compile -L . hello-python.scm -- /orchestrate

# On a Linux host (verification binary) :
guile --no-auto-compile -L . hello-python.scm -- \
    /path/orchestrator-translator --instances dir:/tmp/w --storage mem
```

The script chains: `(gnuai 'status)` → `cond` (training branch if no
`.nn` model) → `(gnuai `(run ...))` with the vectorized prompt →
`(gnuai 'result)`.

## 6. Training the model

### 6.1 HuggingFace data → PostgreSQL

`examples/h2o-hydrogen/train-h2o.scm` shows the complete pipeline :

1. **Download** the HF data (curl, or wget as fallback) :
   `https://huggingface.co/datasets/Bocklitz-Lab/ChemQuests/resolve/main/qa.jsonl`
   (952 chemistry Q&A pairs, plus 6 dedicated H2O→H2 pairs).
2. **Convert** to NDJSON/TSV (pure Scheme: minimal JSON parse, sha256sum).
3. **Ingest** into PostgreSQL via `COPY` :
   ```sql
   COPY training_data (source_url, content, checksum) FROM 'h2o.tsv' WITH (FORMAT text);
   ```
4. **Train** with `inference-translator/scripts/train-from-db.py` :
   ```sh
   python3 train-from-db.py --cache cache.ndjson --topology 10,20,5 \
       --epochs 20 --out model-h2o.nn
   ```
   The cache is exported from the table (`row_to_json ... order by id desc limit 50000`).

Environment variables: `WORK` (working directory, default `/tmp/h2o-work`),
`DB_CONNINFO` (`host=127.0.0.1 user=gnuai password=gnuai dbname=gnuai`),
`TRAINER` (path to the training script).

### 6.2 Several HuggingFace sources

`examples/hello-python/train-hf.sh` chains several HF sources with
resume on rate-limit (429) ; `train-hf.scm` does the vectorization in Scheme.

### 6.3 The `.nn` model

`.nn v5` format: topology `10,20,5`, trained weights (here 300 weights).
Pass it to the script: `hello-python.scm -- /orchestrate model.nn`.

## 7. Testing on the Hurd VM (QEMU)

```sh
# host: build the translators for Hurd (pre-generated configure, no
# autoconf in the guest), copy examples/ + sources :
scp -P 2222 hurd-src.tar.gz root@127.0.0.1:/root/

# guest: build + mount the node with dummy instances
cd /root/orchestrator-translator && ./configure && make
mkdir -p /root/orc-scm
: > /root/orc-scm/llm1.in
printf 'Output:\n[0]: 0.9\n' > /root/orc-scm/llm1.out
settrans -a /orchestrate /root/orchestrator-translator/src/orchestrator-translator \
    --instances dir:/root/orc-scm --storage mem

# run the examples
cd /root/examples/hello-python           && guile --no-auto-compile -L . hello-python.scm -- /orchestrate
cd /root/examples/python-two-functions     && guile --no-auto-compile -L . write-python.scm -- /orchestrate
cd /root/examples/h2o-hydrogen             && guile --no-auto-compile -L ../hello-python train-h2o.scm -- /orchestrate
```

Each run consumes the content of `llm1.out` (mock): reset it between
two runs. `write-python.scm` writes the requested Python code into
`sortie-prompt.txt` / `sortie-prompt.py`.

## 8. Troubleshooting

| Symptom | Cause / fix |
|---|---|
| `gnuai-open: program not found or not executable: "/home/claire/..."` | **host** path given inside the VM → use `/orchestrate` or a guest path |
| `EOF from the pipe … use the node path` | on Hurd the binary refuses pipe mode: launch it with `settrans`, target the node |
| `{"invalid": "eof"}` in node mode | answer not ready yet: the client already polls 10 s ; otherwise node not mounted (`settrans /orchestrate` → EBUSY = OK) |
| run stuck `"state": "running"` | dummy instance consumed: rewrite `llm1.out` |
| `curl` missing (Hurd image) | `train-h2o.scm` uses `wget` as fallback |
| `model-h2o.nn` not created | check `TRAINER` / the trainer path ; the script now prints an explicit error |

## 9. References

- Embedded ANSI Common Lisp: `docs/standards/common-lisp/` (`ansi-cl.json` + `common-lisp-features.json`, HyperSpec/CLHS) — queryable via `(spec "common-lisp")`.
- Examples: `examples/hello-python/`, `examples/python-two-functions/`, `examples/h2o-hydrogen/`.
- Scheme regression suite for the protocol: `tests/test_scheme.sh` in `orchestrator-translator` and `data-base-translator`.
