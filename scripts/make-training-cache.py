#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Convert hf-data/all.ndjson → training-cache.ndjson (vector outputs for train-from-db.py)."""
import json, sys
N_IN, N_OUT = 10, 5
def text_to_vec(text, n):
    buckets = [0]*256
    for b in text.encode('utf-8','replace'): buckets[b] += 1
    total = len(text.encode('utf-8','replace'))
    return [sum(buckets[(i*256)//n:min(((i+1)*256)//n or ((i*256)//n+1),256)]) / total if total else 0.0 for i in range(n)]
src = sys.argv[1] if len(sys.argv)>1 else "/home/claire/GNU-AI/hf-data/all.ndjson"
dst = sys.argv[2] if len(sys.argv)>2 else "/home/claire/GNU-AI/hf-data/training-cache.ndjson"
n = 0
with open(dst,"w") as f:
    for line in open(src, encoding="utf-8", errors="replace"):
        try:
            r = json.loads(line)
            c = json.loads(r.get("content","{}"))
            inp, outp = c.get("input",""), c.get("output","")
            if not inp or not outp: continue
            f.write(json.dumps({"content": json.dumps({"input": inp[:2000], "output": text_to_vec(outp[:500], N_OUT)}, ensure_ascii=False)}, ensure_ascii=False)+"\n")
            n += 1
        except: pass
print(f"{n} pairs -> {dst}", file=sys.stderr)
