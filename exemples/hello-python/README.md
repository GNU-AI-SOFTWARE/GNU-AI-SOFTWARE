<!--
SPDX-License-Identifier: GPL-3.0-or-later
SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
-->

# Exemple — appel conditionnel : « hello world » en Python

Cet exemple montre le protocole **scriptable** de GNU AI : chaque
appel est **une ligne JSON écrite sur le nœud, une ligne JSON lue en
retour**, et la logique conditionnelle vit dans le script appelant
(pas dans le translator).

## Scénario

Écrire un « hello world » en Python avec GNU AI, **avec entraînement
préalable sur différentes sources HuggingFace** quand aucun modèle
entraîné n'est disponible :

```
{"command": "status"}                     → la flotte répond ?
   SI modèle .nn disponible               → chargement sur /llm1
   SINON                                  → train-hf.sh (3 sources HF)
run {vecteur du prompt "hello world…"}    → soumission à la flotte
{"command": "result"}                     → la réponse du run
```

## Fichiers

| Fichier | Rôle |
|---|---|
| `hello-python.sh` | l'exemple d'**appel conditionnel** sur `/orchestrate` (4 commandes JSON) |
| `hello-python.scm` + `gnuai.scm` | **le même exemple en Scheme pur (R7RS)** : `cond`/`let`/`map` pilotent les appels, chaque commande est une S-expression (`(run #:instances 1 … #:aggregate mean)`) |
| `train-hf.sh` | entraînement multi-sources HuggingFace → modèle `.nn` |
| `prompt2vec.py` | vectorise le prompt texte (histogramme d'octets, comme `scripts/make-training-cache.py`) |

## Appels en syntaxe Scheme

Toute ligne commençant par `(` est lue comme une **S-expression R7RS**
par `/orchestrate` et `/db` : mêmes commandes, mêmes mots-clés qu'en
JSON préfixés par `#:`, mêmes bornes, mêmes réponses JSON :

```scheme
(status)
(spec #:name "lisp")
(run #:instances 1 #:topologies ("10,20,5") #:input (0.5 0.3)
     #:aggregate mean)
```

```console
$ guile -L . hello-python.scm -- ../../orchestrator-translator/src/orchestrator-translator
[1] status : {"run_id": 0, "state": "idle", ...}
[2] aucun modèle — branche entraînement : sh train-hf.sh
[3] run soumis : {"run_id": 1, "state": "done", "output": "[0.9]", ...}
[4] résultat du run : {"run_id": 1, "state": "done", ...}
```

## Utilisation

Mode vérification (tout host POSIX, sans Hurd ni PostgreSQL — le même
moteur sur les flux standard) :

```console
$ sh hello-python.sh ../../orchestrator-translator/src/orchestrator-translator
[1] status OK — flotte en ligne : {"run_id": 0, ...}
[2] aucun modèle fourni — branche conditionnelle : entraînement HuggingFace
[3] prompt : "ecris un hello world en python"
    vecteur (10) : [0.043, 0.087, ...]
    run soumis : {"run_id": 1, "state": "submitted"}
[4] résultat du run : {"run_id": 1, "state": "done", "output": [...]}
```

Avec un modèle entraîné (entraînement multi-sources HF d'abord) :

```console
$ sh train-hf.sh                                   # 3 sources HF → model-hello-python.nn
$ sh hello-python.sh /orchestrate model-hello-python.nn   # mode Hurd, nœud monté
```

## Les 3 sources HuggingFace de `train-hf.sh`

| Source | Dataset HF | Contenu |
|---|---|---|
| python | `iamtarun/python_code_instructions_18k_alpaca` | instructions → code Python |
| général | `llamafactory/tiny-supervised-dataset` | instructions EN variées |
| français | `kloodia/alpaca_french` | instructions FR (Alpaca) |

Téléchargées en NDJSON `{"source_url", "content", "checksum"}`, ingérées
 dans `/db` (`training_data`, dédupliquées par SHA-256), puis un modèle
`.nn` est entraîné sur l'ensemble fusionné via `scripts/train-from-hf.sh`.

## Variables d'environnement

`PROMPT` (défaut « ecris un hello world en python »), `TOPOLOGY`
(`10,20,5`), `N_IN` (10), `HELLO_AUTO_TRAIN=1` pour lancer
automatiquement `train-hf.sh` dans la branche conditionnelle,
`EPOCHS`, `MODEL_OUT`, `SAMPLE` pour l'entraînement.
