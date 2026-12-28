<!--
SPDX-License-Identifier: GPL-3.0-or-later
SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
-->

# Standards de référence embarqués de GNU AI

Ce répertoire archive les **standards des langages Lisp** connus de
GNU AI et servis en lecture seule par la commande JSON `spec` de
`/orchestrate` (orchestrator-translator) et `/db` (data-base-translator) :

| Répertoire | Langage | Standard | Commande `spec` |
|---|---|---|---|
| [`common-lisp/`](common-lisp/) | Common Lisp | ANSI X3.226-1994 (INCITS 226-1994), HyperSpec 7.0 | `(spec "common-lisp")` / `(spec "ansi-cl")` / `(spec "cl")` |

Chaque sous-répertoire contient :

- un **README.md** décrivant le standard, son URL canonique et son rôle ;
- un **JSON de métadonnées** (`ansi-cl.json`) : version, URL,
  paquetages, chapitres CLHS, fonctionnalités ;
- un **JSON de fonctionnalités** (`common-lisp-features.json`) :
  inventaire complet du langage (chapitres CLHS, paquetages ANSI,
  livres de référence, implémentations majeures).

Le standard R7RS (Scheme) a été retiré de ce dépôt le 2026-12-28 au
profit du standard ANSI Common Lisp.

## Voir aussi

- [HOWTO — Scripting GNU AI](../HOWTO-scheme-scripting.md) (commande `spec`)
- <https://www.lispworks.com/documentation/HyperSpec/Front/> et
  <https://www.cs.cmu.edu/Groups/AI/html/cltl/cltl2.html>
