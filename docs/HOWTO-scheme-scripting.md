# HOWTO — Scripter GNU AI en Scheme (Lisp) et entraîner le modèle

> SPDX-License-Identifier: GPL-3.0-or-later
>
> Ce guide explique comment piloter GNU AI **entièrement en Scheme (R7RS)**
> — la même syntaxe, les mêmes structures de contrôle (`if`, `cond`,
> `let`, `map`, `quasiquote`…) et les mêmes mots-clés que le protocole JSON,
> précédés du marqueur de mot-clé R7RS `#:name` — puis comment **entraîner**
> un modèle `.nn` à partir de données HuggingFace.

---

## 1. Le protocole en deux lignes

GNU AI se pilote par des **nœuds de fichiers** (translators Hurd) :

```
ON ÉCRIT une S-expression sur le nœud  →  ON RELIT une ligne JSON

exemple :  (status)          →  {"run_id": 0, "state": "idle", ...}
           (run #:instances 1 #:topologies ("2,4,1") #:input (0.5 0.3) #:aggregate mean)
                              →  {"run_id": 1, "state": "done", "output": "[0.9]", ...}
```

- `/orchestrate` : orchestrateur de la flotte de neurones (`/llm1`, `/llm2`…).
- `/db` : base de données (PostgreSQL) — mêmes commandes plus `ingest`, `query`…

Sur un hôte POSIX quelconque (Linux, test), le **binaire de vérification**
parle le même protocole sur stdin/stdout — pratique pour les tests :

```sh
printf '(status)\n' | ./orchestrator-translator --instances dir:/tmp/w --storage mem
```

## 2. Syntaxe Scheme acceptée par le lecteur C (`src/scheme.c`)

| Écriture | Signification |
|---|---|
| `(run #:input (0.5 0.3))` | liste + mot-clé R7RS |
| `(:input (0.5 0.3))` | mot-clé Common Lisp accepté aussi |
| `'a`, `` `a ``, `,a`, `,@a`, `#'a` | reader macros quote/quasiquote/unquote |
| `(quote a)` | équivalent de `'a` |
| `#(1 2 3)` | vecteur |
| `#x1F #b101 #o17` | entiers en base 16/2/8 |
| `3/4` | rationnel |
| `#\a` | caractère |
| `\|symbole avec espaces\|` | symbole |
| `#t #f t nil` | booléens |
| `#\| commentaire bloc \|#` (imbricables) | commentaire |

Toute ligne commençant par `(`, `'`, `` ` `` ou `#|` est lue comme une
S-expression ; sinon c'est du JSON classique.

## 3. Commandes disponibles sur `/orchestrate`

```scheme
(status)                                  ; état de la flotte
(spec "r7rs")                             ; spec R7RS embarquée (SRFI, libs, docs.scheme.org)
(agents)                                  ; registre des 72 agents
(run #:instances 1 #:topologies ("10,20,5")
     #:input (0.0 0.17 0.0 ...)           ; vecteur d'entrée (prompt vectorisé)
     #:aggregate mean)                    ; stratégie d'agrégation
(result)                                  ; résultat du dernier run
```

## 4. Le client Scheme `gnuai.scm` (transport)

```scheme
(use-modules (gnuai))                     ; -L . pour le trouver
(gnuai-open "/orchestrate")               ; nœud monté (Hurd)
;; ou, sur hôte de test : binaire + options en pipe
;; (gnuai-open "/path/orchestrator-translator --instances dir:/tmp/w --storage mem")
(gnuai 'status)                           ; => "{\"run_id\": 0, ...}"
(gnuai '(run #:instances 1 #:topologies ("10,20,5")
             #:input (0.5 0.3) #:aggregate mean))
(gnuai 'result)
(gnuai-close)
```

Deux transports :
- **nœud monté** (`/orchestrate`) : le fichier est ouvert en `r+` ; la lecture
  ne bloque pas, le client fait `seek 0` + poll (10 s max) jusqu'à la réponse ;
- **binaire de vérification** (pipe) : `read-line` bloquant, buffer de ligne.

## 5. Exemple complet — hello world Python conditionnel

`exemples/hello-python/hello-python.scm` (commentaires style Delannoy) :

```sh
# Sur la VM Hurd (nœud monté) :
guile --no-auto-compile -L . hello-python.scm -- /orchestrate

# Sur hôte Linux (binaire de vérification) :
guile --no-auto-compile -L . hello-python.scm -- \
    /path/orchestrator-translator --instances dir:/tmp/w --storage mem
```

Le script enchaîne : `(gnuai 'status)` → `cond` (branche entraînement si pas
de modèle `.nn`) → `(gnuai `(run ...))` avec le prompt vectorisé →
`(gnuai 'result)`.

## 6. Entraîner le modèle

### 6.1 Données HuggingFace → PostgreSQL

`exemples/h2o-hydrogen/train-h2o.scm` montre le pipeline complet :

1. **Télécharger** les données HF (curl, ou wget en repli) :
   `https://huggingface.co/datasets/Bocklitz-Lab/ChemQuests/resolve/main/qa.jsonl`
   (952 paires question/réponse de chimie, plus 6 paires H2O→H2 dédiées).
2. **Convertir** en NDJSON/TSV (pur Scheme : parse JSON minimal, sha256sum).
3. **Ingérer** dans PostgreSQL par `COPY` :
   ```sql
   COPY training_data (source_url, content, checksum) FROM 'h2o.tsv' WITH (FORMAT text);
   ```
4. **Entraîner** avec `inference-translator/scripts/train-from-db.py` :
   ```sh
   python3 train-from-db.py --cache cache.ndjson --topology 10,20,5 \
       --epochs 20 --out model-h2o.nn
   ```
   Le cache est exporté de la table (`row_to_json ... order by id desc limit 50000`).

Variables d'environnement : `WORK` (répertoire de travail, défaut `/tmp/h2o-work`),
`DB_CONNINFO` (`host=127.0.0.1 user=gnuai password=gnuai dbname=gnuai`),
`TRAINER` (chemin du script d'entraînement).

### 6.2 Plusieurs sources HuggingFace

`exemples/hello-python/train-hf.sh` enchaîne plusieurs sources HF avec
reprise sur rate-limit (429) ; `train-hf.scm` fait la vectorisation en Scheme.

### 6.3 Le modèle `.nn`

Format `.nn v5` : topologie `10,20,5`, poids entraînés (ici 300 poids).
On le passe au script : `hello-python.scm -- /orchestrate model.nn`.

## 7. Tester sur la VM Hurd (QEMU)

```sh
# hôte : compiler les translators pour Hurd (configure pré-généré, pas
# d'autoconf dans le guest), copier exemples/ + sources :
scp -P 2222 hurd-src.tar.gz root@127.0.0.1:/root/

# guest : build + montage du nœud avec instances factices
cd /root/orchestrator-translator && ./configure && make
mkdir -p /root/orc-scm
: > /root/orc-scm/llm1.in
printf 'Output:\n[0]: 0.9\n' > /root/orc-scm/llm1.out
settrans -a /orchestrate /root/orchestrator-translator/src/orchestrator-translator \
    --instances dir:/root/orc-scm --storage mem

# lancer les exemples
cd /root/exemples/hello-python           && guile --no-auto-compile -L . hello-python.scm -- /orchestrate
cd /root/exemples/python-two-functions     && guile --no-auto-compile -L . write-python.scm -- /orchestrate
cd /root/exemples/h2o-hydrogen             && guile --no-auto-compile -L ../hello-python train-h2o.scm -- /orchestrate
```

Chaque run consomme le contenu de `llm1.out` (mock) : le réinitialiser entre
deux runs. `write-python.scm` écrit le code Python demandé dans
`sortie-prompt.txt` / `sortie-prompt.py`.

## 8. Dépannage

| Symptôme | Cause / remède |
|---|---|
| `gnuai-open: program not found or not executable: "/home/claire/..."` | chemin **hôte** donné dans la VM → utiliser `/orchestrate` ou un chemin guest |
| `EOF from the pipe … use the node path` | sur Hurd le binaire refuse le mode pipe : le lancer avec `settrans`, viser le nœud |
| `{"invalid": "eof"}` en mode nœud | réponse pas encore prête : le client poll déjà 10 s ; sinon nœud non monté (`settrans /orchestrate` → EBUSY = OK) |
| run bloqué `"state": "running"` | instance factice consommée : réécrire `llm1.out` |
| `curl` absent (image Hurd) | `train-h2o.scm` utilise `wget` en repli |
| `model-h2o.nn` non créé | vérifier `TRAINER` / le chemin du trainer ; le script affiche désormais une erreur explicite |

## 9. Références

- R7RS embarqué : `docs/standards/r7rs/` (r7rs.pdf + `scheme-features.json`, 75 SRFI) — interrogeable via `(spec "r7rs")`.
- Exemples : `exemples/hello-python/`, `exemples/python-two-functions/`, `exemples/h2o-hydrogen/`.
- Suite de régression Scheme du protocole : `tests/test_scheme.sh` dans `orchestrator-translator` et `data-base-translator`.
