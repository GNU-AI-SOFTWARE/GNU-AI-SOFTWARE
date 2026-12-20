# Ingestion HuggingFace — 2026-12-20

Données d'entraînement chargées depuis HuggingFace (Salesforce/wikitext,
corpus canonique) dans la base workspace `~/db/workspace.json` :

| Config | Splits | Enregistrements |
|---|---|---|
| wikitext-2-raw-v1 | train/validation/test | ~36 500 (complet) |
| wikitext-103-raw-v1 | train (2 shards) + validation + test | ~608 000 |
| **Total** | | **644 862 enregistrements** (~513 Mo JSON) |

- Parquet téléchargés (refs/convert/parquet) et mis en cache : `~/db/hf/…`
- Chaque entrée : `type=hf`, `url=hf://datasets/Salesforce/wikitext/<config>/<split>#<n>`,
  `checksum` SHA-256, `contenu` texte — ingérée via `launch_inference.py`
  (verrou flock + écriture atomique).
- Scripts : `scripts/hf_ingest.py`, `scripts/hf_ingest_rest.py` (reprise par row groups).
- Note : la VM Hurd (QEMU) a perdu son FS après plusieurs crashes du nœud `/db` ;
  le miroir PostgreSQL de la VM n'a pas pu être finalisé — la base source de vérité
  reste `~/db/workspace.json` côté hôte.
