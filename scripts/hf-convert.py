#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Convert HF dataset files (json/jsonl/parquet) → NDJSON for training_data.
Each output line: {"source_url": "hf://...", "content": "{...json with input/output...}"}
"""
import json, sys, os, hashlib

def convert(src, out, tag, kind, maxr):
    n = 0
    def emit(f, inp, outp):
        nonlocal n
        if n >= maxr: return False
        if not inp and not outp: return True
        content = json.dumps({"input": str(inp)[:4000], "output": str(outp)[:4000], "kind": kind}, ensure_ascii=False)
        f.write(json.dumps({"source_url": tag, "content": content}, ensure_ascii=False) + "\n")
        n += 1
        return True

    with open(out, "w") as f:
        if src.endswith(".parquet"):
            import pyarrow.parquet as pq
            t = pq.read_table(src)
            for batch in t.to_batches(max_chunksize=1000):
                for r in batch.to_pylist():
                    if n >= maxr: break
                    inp = r.get("instruction") or r.get("question") or r.get("input") or r.get("prompt") or r.get("text") or r.get("code") or ""
                    outp = r.get("output") or r.get("answer") or r.get("response") or r.get("content") or ""
                    if isinstance(r.get("messages"), list):
                        msgs = r["messages"]
                        inp = " ".join(m.get("content","") for m in msgs if m.get("role") in ("user","human")) or inp
                        outp = " ".join(m.get("content","") for m in msgs if m.get("role") in ("assistant","gpt")) or outp
                    emit(f, inp, outp)
        elif src.endswith(".jsonl"):
            for line in open(src, encoding="utf-8", errors="replace"):
                if n >= maxr: break
                line = line.strip()
                if not line: continue
                try: r = json.loads(line)
                except: continue
                inp = r.get("instruction") or r.get("question") or r.get("input") or r.get("prompt") or r.get("text") or ""
                outp = r.get("output") or r.get("answer") or r.get("response") or r.get("code") or ""
                if isinstance(r.get("messages"), list):
                    msgs = r["messages"]
                    inp = " ".join(m.get("content","") for m in msgs if m.get("role") in ("user","human")) or inp
                    outp = " ".join(m.get("content","") for m in msgs if m.get("role") in ("assistant","gpt")) or outp
                if r.get("instruction") and r.get("output"):
                    inp = (str(r.get("instruction","")) + " " + str(r.get("input",""))).strip()
                    outp = r.get("output","")
                emit(f, inp, outp)
        elif src.endswith(".json"):
            raw = open(src, encoding="utf-8", errors="replace").read()
            try: data = json.loads(raw)
            except: data = []
            if isinstance(data, dict):
                for k in ("data","rows","examples"):
                    if k in data and isinstance(data[k], list):
                        data = data[k]; break
                else:
                    data = [data]
            for r in data:
                if n >= maxr: break
                if not isinstance(r, dict): continue
                inp = r.get("instruction") or r.get("question") or r.get("input") or r.get("prompt") or r.get("text") or ""
                outp = r.get("output") or r.get("answer") or r.get("response") or r.get("code") or r.get("content") or ""
                convs = r.get("conversations") or r.get("messages")
                if isinstance(convs, list):
                    inp = " ".join(m.get("value",m.get("content","")) for m in convs if m.get("from",m.get("role")) in ("human","user")) or inp
                    outp = " ".join(m.get("value",m.get("content","")) for m in convs if m.get("from",m.get("role")) in ("gpt","assistant")) or outp
                if r.get("instruction") and r.get("output"):
                    inp = (str(r.get("instruction","")) + " " + str(r.get("input",""))).strip()
                    outp = r.get("output","")
                emit(f, inp, outp)
    print(f"  {n} rows -> {out}", file=sys.stderr)

if __name__ == "__main__":
    convert(sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4], int(sys.argv[5]))
