# Host OOM debug — 2026-12-20

## Symptom
`hf_ingest.py` killed by the kernel (exit -9, OOM killer) during the
HuggingFace ingestion, at ~600k records.

## Root causes (host, 7.5 GiB RAM)
1. `pq.read_table()` loaded a 157 MiB parquet ENTIRELY into memory.
2. `db_save()` used `json.dumps(data)`: the whole store (500+ MiB of JSON)
   was materialized as ONE string on top of the Python dict → peak > 6 GiB.
3. The full store dict stays in RAM at each save: floor ~5.5 GiB
   at 870k records → OOM inevitable around ~1.3 M records.

## Fixes applied
- `hf_ingest.py`: row-group reads (`iter_batches`, CHUNK=20 000),
  resume without duplicates (counts URLs already present), periodic save.
- `launch_inference.py` `db_save()`: `json.dump(data, f)` streaming to a
  tmp file + `os.replace` (no more giant string). Atomic write +
  flock lock preserved.

## Result
- 868 249 HF records in ~/db/workspace.json (692 MiB, valid JSON,
  checked after each stop).
- The memory peak now comes only from the dict; beyond ~1 M
  records on 7.5 GiB, migrate the store to append-only JSONL or
  SQLite (noted recommendation).
- The script being resumable, rerunning `python3 hf_ingest.py` continues without
  duplicates.
