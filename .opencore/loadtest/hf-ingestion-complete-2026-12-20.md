# Ingestion HuggingFace COMPLÈTE — 2026-12-20 (avec surveillance RAM)

Corpus : `Salesforce/wikitext` (wikitext-2-raw-v1 + wikitext-103-raw-v1, tous splits).

## Résultat

- **977 864 enregistrements uniques** (dédup par SHA-256) dans
  `~/db/hf/training.jsonl` (709 Mo, JSONL streamé, 1 par ligne).
- ~1,85 M de lignes lues dans les parquet (2 shards train de 900 675 + val/test).
- Parquet conservés en cache : `~/db/hf/parquet/…` (~325 Mo).

## Surveillance RAM (moniteur toutes les 5 s, log `~/db/hf/ram.log`)

| Métrique | Valeur |
|---|---|
| RSS processus (pic) | **374 Mo (4,8 %)** |
| MemAvailable min | **5 126 Mo** (max 5 555) |
| Alertes RAM < 500 Mo | **0** |

Le store JSONL append-only + set de checksums borne la mémoire : aucun OOM,
contrairement à l'approche JSON-entier (voir `reviews/oom-host-debug-2026-12-20.md`).

## Reproductibilité

`scripts/hf_ingest_all.py` — reprisable (fichier `.seen`), re-télécharge
automatiquement un parquet corrompu (validation magic bytes pyarrow).
