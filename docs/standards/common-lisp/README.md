<!--
SPDX-License-Identifier: GPL-3.0-or-later
SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
-->

# Standard de référence embarqué : ANSI Common Lisp (X3.226-1994 / INCITS 226-1994)

Ce répertoire archive la **référence embarquée** du standard
**ANSI Common Lisp** (1994, réaffirmé en 1999) — le standard Lisp de
référence de GNU AI depuis le retrait de R7RS (2026-12-28). Il est destiné à être
servi par la commande JSON `spec` de GNU AI et des translators :

```console
$ echo '{"command": "spec", "name": "common-lisp"}' | tee /orchestrate   # ou /db
{"spec": "common-lisp", "title": "ANSI Common Lisp — INCITS 226-1994 (X3.226-1994), HyperSpec 7.0", "language": "common-lisp", "version": "1994", "url": "https://www.lispworks.com/documentation/HyperSpec/Front/", "packages": […], "features": […]}
```

| Fichier | Rôle |
|---|---|
| `ansi-cl.json` | métadonnées embarquées (version ANSI 1994, URL canonique HyperSpec, paquetages prédéfinis, chapitres CLHS, fonctionnalités du langage) |
| `common-lisp-features.json` | **toutes les fonctionnalités du langage Common Lisp** selon la HyperSpec (CLHS) et CLtL2 : paquetages prédéfinis, chapitres 1–26 de la CLHS, livres de référence (CLtL2, Practical Common Lisp, On Lisp, Let Over Lambda), implémentations majeures |

- **URL canonique (HyperSpec 7.0)** : <https://www.lispworks.com/documentation/HyperSpec/Front/>
- **Référence imprimée** : *Common Lisp the Language, 2nd Edition* (Guy L. Steele Jr.) — <https://www.cs.cmu.edu/Groups/AI/html/cltl/cltl2.html>
- **Publié** : 1994-10-01 (ANSI X3.226-1994), réaffirmé R1999
- **Archivé** : 2026-12-28
- **Note** : contrairement à R7RS (domaine public, PDF embarqué), le texte
  ANSI est une norme payante : la **HyperSpec** en est la forme canonique
  en ligne ; aucun PDF n'est embarqué ici.

Ce document est la source de référence des **fonctionnalités du langage
Common Lisp** connues de GNU AI (paquetages `COMMON-LISP`/`CL`,
`COMMON-LISP-USER`/`CL-USER`, `KEYWORD`, CLOS, système de conditions,
macros, boucle `LOOP`, valeurs multiples, etc.), servies en lecture seule
par la commande JSON `spec` de `/orchestrate` (orchestrator-translator) et
de `/db` (data-base-translator), y compris dans les miroirs
`GNU-Linux/translators/`.

## Différences clés avec le standard R7RS (Scheme) embarqué

| Aspect | R7RS (Scheme) | ANSI Common Lisp |
|---|---|---|
| Portée | lexicale stricte | lexicale + dynamique (`special`) |
| Espaces de noms | un seul | deux (fonctions / valeurs) |
| Standard | rapport ~50 pages, domaine public | norme ANSI, HyperSpec en ligne |
| POO | pas dans le noyau | **CLOS** intégré (fonctions génériques, MOP) |
| Conditions | `guard`, `raise` | **conditions + restarts** |
| Bibliothèques | `(scheme base)`, SRFI… | paquetages ANSI + écosystème Quicklisp/ASDF |
