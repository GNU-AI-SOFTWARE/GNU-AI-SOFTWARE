# HuggingFace ingestion — 2026-12-20

Training data loaded from HuggingFace (Salesforce/wikitext,
canonical corpus) into the workspace store `~/db/workspace.json`:

| Config | Splits | Records |
|---|---|---|
| wikitext-2-raw-v1 | train/validation/test | ~36 500 (complete) |
| wikitext-103-raw-v1 | train (2 shards) + validation + test | ~608 000 |
| **Total** | | **644 862 records** (~513 MiB JSON) |

- Parquets downloaded (refs/convert/parquet) and cached: `~/db/hf/…`
- Each entry: `type=hf`, `url=hf://datasets/Salesforce/wikitext/<config>/<split>#<n>`,
  SHA-256 `checksum`, text `contenu` — ingested via `launch_inference.py`
  (flock lock + atomic write).
- Scripts: `scripts/hf_ingest.py`, `scripts/hf_ingest_rest.py` (row-group resume).
- Note: the Hurd VM (QEMU) lost its FS after several `/db` node crashes;
  the VM's PostgreSQL mirror could not be finalized — the source of truth remains
  `~/db/workspace.json` on the host.
