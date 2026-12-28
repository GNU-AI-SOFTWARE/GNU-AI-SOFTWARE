# COMPLETE HuggingFace ingestion — 2026-12-20 (with RAM monitoring)

Corpus: `Salesforce/wikitext` (wikitext-2-raw-v1 + wikitext-103-raw-v1, all splits).

## Result

- **977 864 unique records** (SHA-256 dedup) in
  `~/db/hf/training.jsonl` (709 MiB, streamed JSONL, 1 per line).
- ~1.85 M lines read from the parquets (2 train shards of 900 675 + val/test).
- Parquets kept in cache: `~/db/hf/parquet/…` (~325 MiB).

## RAM monitoring (monitor every 5 s, log `~/db/hf/ram.log`)

| Metric | Value |
|---|---|
| Process RSS (peak) | **374 MiB (4.8%)** |
| MemAvailable min | **5 126 MiB** (max 5 555) |
| RAM alerts < 500 MiB | **0** |

The append-only JSONL store + checksum set bounds memory: no OOM,
unlike the whole-JSON approach (see `reviews/oom-host-debug-2026-12-20.md`).

## Reproducibility

`scripts/hf_ingest_all.py` — resumable (`.seen` file), automatically re-downloads
a corrupted parquet (pyarrow magic bytes validation).

## Loading into the Hurd VM (2026-12-20)

- `training.jsonl.gz` (247 MiB, gzip -9) transferred into the VM:
  `/root/db/hf/training.jsonl.gz` — **integrity verified** (`gzip -t` OK) and
  **977 864 lines confirmed** in streaming (`zcat | wc -l`, without decompressing
  to disk so as not to saturate the 3 GiB Hurd FS).
- Source recorded in `/root/db/urls.txt`.
- Note: the VM (fresh CI copy) no longer has PostgreSQL installed; the SQL mirror
  of `/db` can be replayed once the package is reinstalled. The training data
  is present and readable in the VM.
