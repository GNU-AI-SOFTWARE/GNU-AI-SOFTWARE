#!/usr/bin/env python3
"""hf_ingest.py — charge les données d'entraînement HuggingFace dans ~/db.

Télécharge les parquet « refs/convert/parquet » de Salesforce/wikitext
(wikitext-2-raw-v1 complet, wikitext-103-raw-v1 complet) et ingère le
texte dans ~/db/workspace.json (branche contexte, type=hf) via les
fonctions verrouillées de launch_inference.py.
"""
import hashlib
import sys
import urllib.request
from pathlib import Path

import pyarrow.parquet as pq

sys.path.insert(0, str(Path(__file__).resolve().parent))
import launch_inference as li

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
CACHE = Path.home() / "db" / "hf"

def download(url, dest):
    if dest.exists() and dest.stat().st_size > 0:
        # Validate the cache before reusing it: a truncated/corrupt file
        # (old crash, manual tampering) must not be fed to the parquet
        # reader — re-download instead.
        try:
            pq.ParquetFile(dest)
            return dest
        except Exception:
            print(f"   cache invalide, re-téléchargement : {dest}", flush=True)
    dest.parent.mkdir(parents=True, exist_ok=True)
    dest.parent.mkdir(parents=True, exist_ok=True)
    tmp = dest.with_suffix(".part")
    req = urllib.request.Request(url, headers={"User-Agent": "hf-ingest/1.0"})
    with urllib.request.urlopen(req, timeout=300) as r, open(tmp, "wb") as f:
        while True:
            chunk = r.read(1 << 20)
            if not chunk:
                break
            f.write(chunk)
    tmp.replace(dest)
    return dest

CHUNK = 20000  # lines per save : bounds memory (no whole read_table)

def main():
    total = 0
    for config, split, url in FILES:
        dest = CACHE / config / split / url.rsplit("/", 1)[-1]
        print(f"== {config}/{split}: {url.rsplit('/',1)[-1]}", flush=True)
        path = download(url, dest)
        pf = pq.ParquetFile(path)
        n = pf.metadata.num_rows
        # resume : skip lines already ingested for this split
        base0 = li.db_load()
        deja = sum(1 for v in base0.get("contexte", {}).values()
                   if isinstance(v, dict) and v.get("type") == "hf"
                   and v.get("url", "").startswith(
                       f"hf://datasets/Salesforce/wikitext/{config}/{split}#"))
        print(f"   {n} lignes dans le parquet, {deja} déjà en base", flush=True)
        vus = 0
        buf = []
        for rg in pf.iter_batches(batch_size=CHUNK):
            for texte in rg.column("text").to_pylist():
                vus += 1
                if vus <= deja:
                    continue
                if texte and texte.strip():
                    buf.append(texte)
            if len(buf) >= CHUNK:
                with li.db_lock():
                    base = li.db_load()
                    branche = base.setdefault("contexte", {})
                    for texte in buf:
                        cle = li.datetime.now(li.timezone.utc).strftime("%Y%m%dT%H%M%S%f")
                        src = f"hf://datasets/Salesforce/wikitext/{config}/{split}#{vus}"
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
                for texte in buf:
                    cle = li.datetime.now(li.timezone.utc).strftime("%Y%m%dT%H%M%S%f")
                    src = f"hf://datasets/Salesforce/wikitext/{config}/{split}#{vus}"
                    branche[cle] = {"titre": src, "type": "hf", "url": src,
                                    "checksum": hashlib.sha256(texte.encode()).hexdigest(),
                                    "contenu": texte}
                li.db_save(base)
            total += len(buf)
        print(f"   total final {total}", flush=True)
    print(f"Terminé : {total} enregistrements HF dans {li.DB_FILE}")

if __name__ == "__main__":
    main()
