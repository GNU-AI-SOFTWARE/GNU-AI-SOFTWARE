# Prochaines phases — GNU AI (après A1b/A3/B3/A4/B4 + phase 4 neurone + autolearn)

> **État au 2026-11-30** : pile complète livrée et sur `main` —
> orchestrateur netfs (A1b), replay/history (A3), ingestion multi-sources
> idempotente + cron (B3), scores + poids appris + `auto` + `watch` (A4),
> feedback `/good` `/bad` + `--from-feedback` + modèles versionnés (B4),
> neurone sparsique 10^12 paramètres `.nn` v3 (phase 4), boucle
> d'auto-apprentissage `autolearn` avec 32 `/llm` (run 32/32 OK,
> `autolearn://run-13` archivé), `/stats` avec flotte /llm1..32.
> Benchmarks VM : forward dense 75,9 µs, forward sparsique 10^12
> 200 ms, run 32 instances ~1 s (`/root/benchmarks/RESULTS.md`).

## C — Prochaines phases proposées

### C1 — Benchmarks automatisés en CI Hurd
- Script `bench32.sh` + résultats JSON/MD versionnés dans le dépôt
  (répertoire `benchmarks/`), rejoués à chaque build de la VM.
- **Acceptation** : `make check` publie un rapport de perf comparatif
  (seuils de non-régression : forward dense < 200 µs, run 32 < 10 s).

### C2 — Persistance des poids appris côté neurone (vrai entraînement)
- Actuellement les poids sont pseudo-aléatoires déterministes ; B4
  versionne le modèle mais n'entraîne pas. Ajouter un `train` côté
  neuron-translator (rétropropagation sur les exemples `autolearn://`
  et `feedback://`), nouveau format `.nn` v4.
- **Acceptation** : après N passes sur un jeu fixe, la loss baisse
  mesurable ; le modèle v4 rechargeable redonne des sorties stables.

### C3 — Flotte 32 /llm permanente + sharding du modèle 10^12
- Monter /llm1..32 au boot de la VM (script de démarrage), sharder le
  modèle sparsique sur plusieurs neurones (couches réparties).
- **Acceptation** : un forward 10^12 réparti sur 4 neurones produit la
  même sortie qu'en local ; `/stats` montre 32 lignes.

### C4 — API HTTP/JSON au-dessus de /orchestrate et /db
- Petit translator HTTP (ou CGI côté Hurd) exposant `POST /run`,
  `GET /watch`, `POST /feedback`.
- **Acceptation** : `curl` contre la VM répond en JSON ; contrats
  identiques au protocole fichiers.

### C5 — Observabilité : métriques Prometheus-style
- `/metrics` sur /orchestrate et /inference : runs, latence, incidents,
  poids appris, autolearn archivés.
- **Acceptation** : scrape régulier sur la VM, compteurs cohérents avec
  la base.

### C6 — Robustesse : reconnexion /db, re-jeu des runs en file d'attente
- File d'attente persistée des descripteurs (reprise après crash du
  translator), reconnexion automatique PostgreSQL.
- **Acceptation** : tuer le translator mid-run, le relancer → le run
  reprend ou est rejoué, aucun trou dans `runs`.

## D — Prochaines phases (tests, benchmarks, industrialisation)

### D1 — Harnais de benchmarks versionné (fait, à pérenniser)
- `GNU-AI-SOFTWARE/benchmarks/` : `unit-tests.sh` (26 tests), `neuron-microbench.c`,
  `loadtest-hurd.sh` ; résultats de référence dans `docs/BENCHMARKS.md`.
- **Acceptation** : un `sh benchmarks/unit-tests.sh` vert sur hôte et VM ;
  seuils de non-régression dans le loadtest (latence run 32 < 2 s, débit > 60 runs/min).

### D2 — CI multi-plateforme
- GitHub Actions : build + `make check` sur Linux pour les 5 translators,
  job séparé VM Hurd (QEMU) pour les mêmes tests + loadtest.
- **Acceptation** : badge vert sur `main`, artefacts de benchmark publiés.

### D3 — Tests de charge continus
- Loadtest Hurd en cron sur la VM, courbe de débit historisée,
  alerte si régression > 20 %.
- **Acceptation** : 7 jours de courbes sans chute inexpliquée.

### D4 — Fuzz des contrats de fichiers/commandes
- Fuzzer maison (ou libFuzzer) sur `network_load` (.nn v2/v3/v4) et sur
  les parsers de commandes /db, /orchestrate, neurone.
- **Acceptation** : 0 crash en 1 h de fuzz ; rejets propres (EINVAL) uniquement.

### D5 — Revue de code systématique + sanitizers en CI
- ASan/UBSan sur tous les tests C en CI (déjà propre localement en 0.1.2).
- Revue documentée des translators Hurd (threads, arènes statiques).

## Compte rendu — où en est le projet (2026-11-30)

| Couche | État | Preuve |
|---|---|---|
| neuron-translator | v1.0 + phase 4 sparsique 10^12 (`.nn` v3) | `make check` 3/3 hôte+VM ; 1 001 002 000 000 params logiques, 31 Mio sur disque |
| data-base-translator | contrat gelé + A3 select + B3 ingest_jobs + A4 aggregator_state + B4 feedback/models | `make check` 4/4 hôte+VM |
| orchestrator-translator | netfs, A3 replay/history, A4 scores/auto/watch, autolearn | `make check` 5/5 hôte+VM ; run 32/32 done |
| inference-translator | B3 `--from`, B4 `/good` `/bad` `--from-feedback`, `/stats` flotte 32 | `make check` 6/6 hôte+VM |
| VM Hurd | benchmarks publiés | `/root/benchmarks/RESULTS.md` |

Boucle d'apprentissage complète : run → score (A4) → autolearn archive
les runs confiants → `--from-feedback` ré-ingère → modèle versionné
(B4). Prochaine marche la plus utile : **C2** (vrai entraînement), puis
**C1** (CI perf).
