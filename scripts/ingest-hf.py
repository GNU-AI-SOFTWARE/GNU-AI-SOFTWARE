#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""ingest-hf.py — read NDJSON {source_url, content} and emit SQL INSERTs to stdout."""
import json, hashlib, sys

src = sys.argv[1] if len(sys.argv) > 1 else "/root/GNU-AI/hf-data/all.ndjson"
print("BEGIN;")
n = 0
for line in open(src, encoding="utf-8", errors="replace"):
    try:
        r = json.loads(line)
        url = r.get("source_url", "").replace("'", "''")
        content = r.get("content", "").replace("'", "''")
        ck = hashlib.sha256(content.encode()).hexdigest()
        print(f"INSERT INTO training_data (source_url, http_status, content, checksum) "
              f"VALUES ('{url}', 200, '{content}', '{ck}') ON CONFLICT (checksum) DO NOTHING;")
        n += 1
        if n % 5000 == 0:
            print(f"-- {n} rows", file=sys.stderr)
    except Exception:
        pass
print("COMMIT;")
print(f"TOTAL {n}", file=sys.stderr)
