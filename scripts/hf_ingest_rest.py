#!/usr/bin/env python3
"""Termine l'ingestion wikitext-103 (shards restants) par row groups."""
import hashlib, sys
from pathlib import Path
import pyarrow.parquet as pq

sys.path.insert(0, str(Path(__file__).resolve().parent))
import launch_inference as li

BASE = "https://huggingface.co/datasets/Salesforce/wikitext/resolve/refs%2Fconvert%2Fparquet"
REST = [
    ("wikitext-103-raw-v1", "train", f"{BASE}/wikitext-103-raw-v1/train/0001.parquet"),
    ("wikitext-103-raw-v1", "validation", f"{BASE}/wikitext-103-raw-v1/validation/0000.parquet"),
    ("wikitext-103-raw-v1", "test", f"{BASE}/wikitext-103-raw-v1/test/0000.parquet"),
]
CACHE = Path.home() / "db" / "hf"
CHUNK = 20000

def main():
    total = 0
    for config, split, url in REST:
        dest = CACHE / config / split / url.rsplit("/", 1)[-1]
        if not (dest.exists() and dest.stat().st_size > 0):
            print(f"== télécharge {url}", flush=True)
            import urllib.request
            dest.parent.mkdir(parents=True, exist_ok=True)
            req = urllib.request.Request(url, headers={"User-Agent": "hf-ingest/1.0"})
            with urllib.request.urlopen(req, timeout=300) as r, open(dest, "wb") as f:
                while True:
                    b = r.read(1 << 20)
                    if not b: break
                    f.write(b)
        print(f"== {config}/{split}", flush=True)
        pf = pq.ParquetFile(dest)
        buf = []
        for rg in pf.iter_batches(batch_size=CHUNK):
            for texte in rg.column("text").to_pylist():
                if texte and texte.strip():
                    buf.append(texte)
            if len(buf) >= CHUNK:
                with li.db_lock():
                    base = li.db_load()
                    branche = base.setdefault("contexte", {})
                    for i, texte in enumerate(buf):
                        cle = li.datetime.now(li.timezone.utc).strftime("%Y%m%dT%H%M%S%f")
                        src = f"hf://datasets/Salesforce/wikitext/{config}/{split}#rg{total+i}"
                        branche[cle] = {"titre": src, "type": "hf", "url": src,
                                        "checksum": hashlib.sha256(texte.encode()).hexdigest(),
                                        "contenu": texte}
                    li.db_save(base)
                total += len(buf); buf = []
                print(f"   total {total}", flush=True)
        if buf:
            with li.db_lock():
                base = li.db_load()
                branche = base.setdefault("contexte", {})
                for i, texte in enumerate(buf):
                    cle = li.datetime.now(li.timezone.utc).strftime("%Y%m%dT%H%M%S%f")
                    src = f"hf://datasets/Salesforce/wikitext/{config}/{split}#tail{total+i}"
                    branche[cle] = {"titre": src, "type": "hf", "url": src,
                                    "checksum": hashlib.sha256(texte.encode()).hexdigest(),
                                    "contenu": texte}
                li.db_save(base)
            total += len(buf)
        print(f"   total final {total}", flush=True)
    print(f"Terminé : {total} enregistrements ajoutés")

if __name__ == "__main__":
    main()
