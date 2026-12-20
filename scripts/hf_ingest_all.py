#!/usr/bin/env python3
"""hf_ingest_all.py — charge TOUT le corpus HuggingFace (wikitext-2 + wikitext-103,
tous splits) en JSONL streamé (~/db/hf/training.jsonl) avec surveillance RAM.

- Jamais de base entière en RAM : append ligne par ligne + index des checksums.
- Reprise : saute les checksums déjà présents (fichier .seen, ~64 octets/sha).
- Moniteur : logue RAM toutes les 5 s dans ~/db/hf/ram.log, alerte si < 500 Mo.
"""
import hashlib, json, os, sys, threading, time, urllib.request
from pathlib import Path
import pyarrow.parquet as pq

BASE = "https://huggingface.co/datasets/Salesforce/wikitext/resolve/refs%2Fconvert%2Fparquet"
FILES = [
    ("wikitext-2-raw-v1", "train", f"{BASE}/wikitext-2-raw-v1/train/0000.parquet"),
    ("wikitext-2-raw-v1", "validation", f"{BASE}/wikitext-2-raw-v1/validation/0000.parquet"),
    ("wikitext-2-raw-v1", "test", f"{BASE}/wikitext-2-raw-v1/test/0000.parquet"),
    ("wikitext-103-raw-v1", "train", f"{BASE}/wikitext-103-raw-v1/train/0000.parquet"),
    ("wikitext-103-raw-v1", "train", f"{BASE}/wikitext-103-raw-v1/train/0001.parquet"),
    ("wikitext-103-raw-v1", "validation", f"{BASE}/wikitext-103-raw-v1/validation/0000.parquet"),
    ("wikitext-103-raw-v1", "test", f"{BASE}/wikitext-103-raw-v1/test/0000.parquet"),
]
HF_DIR = Path.home() / "db" / "hf"
JSONL = HF_DIR / "training.jsonl"
SEEN = HF_DIR / "training.seen"
RAMLOG = HF_DIR / "ram.log"
CHUNK = 20000

_stop = False
def ram_monitor():
    with open(RAMLOG, "a") as f:
        while not _stop:
            with open("/proc/meminfo") as m:
                info = dict(l.split(":") for l in m.read().splitlines())
            avail = int(info["MemAvailable"].split()[0]) // 1024
            f.write(f"{time.strftime('%H:%M:%S')} MemAvailable={avail} Mo\n"); f.flush()
            if avail < 500:
                f.write(f"{time.strftime('%H:%M:%S')} ALERTE RAM < 500 Mo\n"); f.flush()
            time.sleep(5)

def load_seen():
    if SEEN.exists():
        return set(SEEN.read_text().split())
    return set()

def main():
    global _stop
    HF_DIR.mkdir(parents=True, exist_ok=True)
    t = threading.Thread(target=ram_monitor, daemon=True); t.start()
    seen = load_seen()
    print(f"déjà vus: {len(seen)} checksums", flush=True)
    total = 0
    for config, split, url in FILES:
        dest = HF_DIR / "parquet" / config / split / url.rsplit("/", 1)[-1]
        def valid(p):
            try:
                pq.ParquetFile(p); return True
            except Exception:
                return False
        if not (dest.exists() and dest.stat().st_size > 0 and valid(dest)):
            if dest.exists():
                print(f"== parquet invalide, re-téléchargement: {dest.name}", flush=True)
                dest.unlink()
            print(f"== télécharge {config}/{split}/{url.rsplit('/',1)[-1]}", flush=True)
            dest.parent.mkdir(parents=True, exist_ok=True)
            req = urllib.request.Request(url, headers={"User-Agent": "hf-ingest/2.0"})
            with urllib.request.urlopen(req, timeout=600) as r, open(dest, "wb") as f:
                while True:
                    b = r.read(1 << 20)
                    if not b: break
                    f.write(b)
            if not valid(dest):
                raise RuntimeError(f"parquet corrompu après téléchargement: {dest}")
        print(f"== {config}/{split}", flush=True)
        pf = pq.ParquetFile(dest)
        n = 0
        with open(JSONL, "a", encoding="utf-8") as out, open(SEEN, "a") as seenf:
            for rg in pf.iter_batches(batch_size=CHUNK):
                for texte in rg.column("text").to_pylist():
                    n += 1
                    if not texte or not texte.strip():
                        continue
                    sha = hashlib.sha256(texte.encode()).hexdigest()
                    if sha in seen:
                        continue
                    seen.add(sha)
                    rec = {"source_url": f"hf://datasets/Salesforce/wikitext/{config}/{split}#{n}",
                           "checksum": sha, "content": texte}
                    out.write(json.dumps(rec, ensure_ascii=False) + "\n")
                    seenf.write(sha + "\n")
                    total += 1
                if n % 100000 == 0:
                    print(f"   {config}/{split}: parquet {n}/{pf.metadata.num_rows}, total {total}", flush=True)
        print(f"   {config}/{split} terminé ({n} lignes lues, total {total})", flush=True)
    _stop = True
    print(f"Terminé : {total} enregistrements dans {JSONL}")

if __name__ == "__main__":
    main()
