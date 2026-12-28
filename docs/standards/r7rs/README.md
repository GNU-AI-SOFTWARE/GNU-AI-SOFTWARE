<!--
SPDX-License-Identifier: GPL-3.0-or-later
SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
-->

# Standard de référence embarqué : R7RS (Scheme), version de développement

Ce répertoire archive la **version de développement** du rapport
officiel **R7RS** du langage Scheme, servie par les commandes JSON
scriptables de GNU AI et des translators :

```console
$ echo '{"command": "spec", "name": "r7rs"}' | tee /orchestrate   # ou /db
{"spec": "r7rs", "title": "Revised^7 Report on the Algorithmic Language Scheme (R7RS)", "language": "scheme", "version": "dev", "url": "https://standards.scheme.org/official/r7rs.pdf", "sha256": "178d…", "bytes": 697630, "file": "docs/standards/r7rs/r7rs.pdf", "libraries": […], "features": […]}
```

| Fichier | Rôle |
|---|---|
| `r7rs.pdf` | le rapport R7RS officiel (697 630 octets, PDF 1.5) |
| `r7rs.json` | métadonnées embarquées (version `dev`, URL canonique, SHA-256, bibliothèques standard, fonctionnalités du langage) |
| `scheme-features.json` | **toutes les fonctionnalités du langage Scheme** selon <https://docs.scheme.org/> : les 75 SRFI (srfi-0…srfi-175, avec nom de bibliothèque R6RS/R7RS et URL), les 5 livres (SICP, TYScheme, Schintro, Scheme Guide, Wikibooks) |

- **URL canonique** : <https://standards.scheme.org/official/r7rs.pdf>
- **SHA-256** : `178d793e9b4ed49706b6ccfca7534d28e627bc6c45615baebda0d765da2cf596`
- **Publié** : 2021-02-13 — editors : Alex Shinn, John Cowan, Arthur A. Gleckler
- **Archivé** : 2026-12-28

Ce document est la source de référence des **fonctionnalités du langage
Scheme** connues de GNU AI (bibliothèques standard `(scheme base)`,
`(scheme char)`, …, macros hygiéniques, continuations de première
classe, `define-library`, `guard`, etc.), servies en lecture seule par
la commande JSON `spec` de `/orchestrate` (orchestrator-translator) et
de `/db` (data-base-translator), y compris dans les miroirs
`GNU-Linux/translators/`.
