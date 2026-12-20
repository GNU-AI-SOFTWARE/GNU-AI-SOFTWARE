# Debug OOM hôte — 2026-12-20

## Symptôme
`hf_ingest.py` tué par le noyau (exit -9, OOM killer) lors de l'ingestion
HuggingFace, à ~600k enregistrements.

## Causes racines (hôte, 7,5 Go RAM)
1. `pq.read_table()` chargeait un parquet de 157 Mo ENTIER en mémoire.
2. `db_save()` utilisait `json.dumps(data)` : la base entière (500+ Mo de JSON)
   était matérialisée en UNE chaîne en plus du dict Python → pic > 6 Go.
3. Le dict complet de la base reste en RAM à chaque save : plancher ~5,5 Go
   à 870k enregistrements → OOM inévitable vers ~1,3 M enregistrements.

## Correctifs appliqués
- `hf_ingest.py` : lecture par row groups (`iter_batches`, CHUNK=20 000),
  reprise sans doublons (compte les URLs déjà présentes), save périodique.
- `launch_inference.py` `db_save()` : `json.dump(data, f)` en streaming sur
  fichier tmp + `os.replace` (plus de chaîne géante). Écriture atomique +
  verrou flock conservés.

## Résultat
- 868 249 enregistrements HF dans ~/db/workspace.json (692 Mo, JSON valide,
  vérifié après chaque arrêt).
- Le pic mémoire vient maintenant uniquement du dict ; au-delà de ~1 M
  enregistrements sur 7,5 Go, migrer le store vers JSONL append-only ou
  SQLite (recommandation notée).
- Le script étant resumable, relancer `python3 hf_ingest.py` continue sans
  doublon.
