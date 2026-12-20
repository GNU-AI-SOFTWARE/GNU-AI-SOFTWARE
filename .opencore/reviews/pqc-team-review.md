# Revue PQC — Code crypto/mathématique (équipe pqc-team)

**Date :** 2026-12-20
**Périmètre :** `/home/claire/GNU-AI/neuron-translator/src/llm.c` + tout fichier de `/home/claire/GNU-AI/*/src/` contenant `sha256`, `crypto`, `random`, `constant-time`.
**Catégories recherchées :** comparaison non constant-time de secrets, PRNG faible, hachage tronqué, buffers sans bornes.
**Fichiers examinés :** `neuron-translator/src/{llm.c,sha256.c,neuron.c,commands.c,llm-cmd.c}`, `data-base-translator/src/{sha256.c,curate.c,contract.c,storage*.c}`, `orchestrator-translator/src/{sha256.c,orchestrate.c,agent.c,...}`, `inference-translator/src/training.c` (`inf_sha256_hex`) et l'ensemble des `*.c` des dépôts pour les patterns `memcmp`/`strcmp` sur digests, `rand`/`srand`/`time(NULL)`, `strcpy`/`sprintf` non bornés.

---

## Findings

### F1 — PRNG faible (xorshift32) pour l'échantillonnage — gravité : **faible**
- **Fichier:ligne :** `neuron-translator/src/llm.c:227-235` (fonction `prng_float`), utilisée en `llm.c:1173` (`sample_token`) et via `llm_sample_row0` / `llm_generate_ex` (`llm.c:1146`, `llm.c:1188`).
- **Explication :** `prng_float` est un xorshift32 (`x^=x<<13; x^=x>>17; x^=x<<5`), PRNG à état 32 bits non cryptographique, avec repli `x ? x : 1u`. La graine provient de l'utilisateur (défaut `1`). Dans l'état actuel du code, ce PRNG ne sert **pas** à dériver de secrets (pas de clé, nonce, IV, token de session) : il n'alimente que la distribution d'échantillonnage de tokens. Le risque est donc latent : toute réutilisation future de ce PRNG pour un identifiant de sécurité serait immédiatement cassable (espace d'état 2³², prédictible).
- **Correctif :** isoler `prng_float` derrière une interface clairement nommée `llm_rng_*` documentée « non cryptographique — ne jamais utiliser pour un secret » ; si un besoin d'aléa de sécurité apparaît (ex. identifiant de run, nonce), utiliser `getrandom(2)` / `/dev/urandom`.

### F2 — Grand buffer stack dans la passe incrémentale — gravité : **faible**
- **Fichier:ligne :** `neuron-translator/src/llm.c:841` — `float attrow[LLM_MAX_SEQ];` avec `LLM_MAX_SEQ = 4096` (`include/llm.h:55`), soit **16 Ko sur la pile** par appel de `llm_forward_step_x`.
- **Explication :** le tableau est borné (indice `s <= pos < LLM_MAX_SEQ`, `llm.c:843-852`), donc pas de dépassement, mais 16 Ko de stack par appel est conséquent pour un *translator* Hurd embarqué (stack souvent limitée à quelques dizaines de Ko par thread). Une récursion ou un appel imbriqué profond pourrait provoquer un épuisement de pile.
- **Correctif :** déplacer `attrow` dans le scratch du modèle (zone déjà allouée en heap, ex. après `OFF_DLOGITS`) ou l'allouer en heap au premier usage ; à défaut, documenter l'empreinte stack de la fonction.

### F3 — ~56 Ko de tableaux stack dans `sample_token` — gravité : **faible**
- **Fichier:ligne :** `neuron-translator/src/llm.c:1101` (`float scaled[LLM_VOCAB]`, 32 Ko), `llm.c:1125` (`bool keep[LLM_VOCAB]`, 8 Ko), `llm.c:1148` (`uint16_t order[LLM_VOCAB]`, 16 Ko), avec `LLM_VOCAB = 8192` (`include/llm.h:46`).
- **Explication :** bornes correctes (`nvoc` plafonné à `LLM_VOCAB`, `llm.c:1104-1106`), mais l'empreinte stack cumulée (~56 Ko) + celle de `llm_generate_ex` (F4) rend la chaîne d'appel vulnérable à l'épuisement de pile sur petite stack embarquée.
- **Correctif :** réutiliser une seule zone scratch du modèle pour `scaled`/`keep`/`order`, ou allouer ces tableaux en heap (ils ne sont utilisés qu'à l'échantillonnage).

### F4 — Buffer stack de 8 Ko dans `llm_generate_ex` — gravité : **faible**
- **Fichier:ligne :** `neuron-translator/src/llm.c:1196` — `uint16_t ctx[LLM_MAX_SEQ];` (8 Ko) ; le buffer `char tok[64]` (`llm.c:1217`) est correctement borné par `llm_decode(..., sizeof tok)`.
- **Explication :** `n` est plafonné à `LLM_MAX_SEQ` (`llm.c:1198`, `llm.c:1209-1210`), donc pas de dépassement ; même remarque d'empreinte stack que F2/F3.
- **Correctif :** idem F2 — zone scratch heap ou buffer statique réutilisable.

### F5 — Initialisation déterministe des poids par PRNG multiplicatif — gravité : **info**
- **Fichier:ligne :** `neuron-translator/src/llm.c:280-282` (`seed = i * 2654435761U`), idem `neuron-translator/src/neuron.c:310-312`, `neuron-translator/src/commands.c:315-318`.
- **Explication :** les poids sont remplis par une suite déterministe (constante multiplicative de Knuth, masque 23 bits). Ce n'est pas de la cryptographie (pas de secret), mais un modèle chargé puis ré-initialisé produira des poids identiques — comportement voulu pour la reproductibilité, à documenter comme tel. Aucun impact sécurité.
- **Correctif :** aucun requis ; ajouter un commentaire « déterministe par conception (reproductibilité) — ne pas utiliser pour du matériel de clé ».

---

## Points conformes (vérifiés, sans finding)

- **Comparaison en temps constant du sceau SHA-256 :** `neuron-translator/src/llm.c:433-436` — comparaison du digest via `volatile uint8_t seal_diff |= digest[i] ^ buf[...]` sur les 32 octets complets, sans early-exit. ✅ conforme.
- **Pas de hachage tronqué :** toutes les empreintes SHA-256 sont utilisées en entier (32 octets / 64 hex) — `sha256.c` (neuron), `dbt_sha256_hex` (data-base, `char out[65]`), `orc_sha256_hex` (orchestrator), `inf_sha256_hex` (inference, `char out[65]`). Les `memcmp` de `data-base-translator/src/curate.c:382,401` comparent des clés de dédup de 65 octets (hash hex complet), pas des secrets. ✅
- **Implémentations SHA-256 conformes FIPS 180-4 :** les trois variantes (`neuron`, `data-base`, `orchestrator`) partagent les mêmes constantes K/H0 et un padding correct (0x80 + zéros + longueur 64 bits big-endian) ; `inf_sha256_hex` (`inference-translator/src/training.c:39-100`) également (padding `((len+8)/64+1)*64`, longueur big-endian). ✅
- **Chargement de fichier borné :** `llm_load_verified` (`llm.c:391-460`) limite la taille à `LLM_FILE_MAX_BYTES` (64 Mo), valide `fsz == off + payload + trailer`, borne `n_merges <= LLM_BPE_MAX_MERGES`, et vérifie les ids `< LLM_VOCAB` avant indexation. ✅
- **Buffers de tokenisation bornés :** `llm_tokenize` (`llm.c:497-505`), `llm_encode` (`llm.c:599-621`), `llm_decode`/`bpe_expand` (`llm.c:605-645`) vérifient `w < outsz` / `w + 1 < outsz` à chaque écrit. ✅
- **Aucun secret en dur** (clé API, mot de passe) trouvé dans les dépôts ; `time(NULL)` n'est utilisé que pour la métadonnée `train_at`, jamais comme graine de secret.

---

## Synthèse

| # | Fichier:ligne | Catégorie | Gravité |
|---|---------------|-----------|---------|
| F1 | neuron-translator/src/llm.c:227 | PRNG faible (xorshift32, usage non-secret) | faible |
| F2 | neuron-translator/src/llm.c:841 | Buffer stack 16 Ko (attrow) | faible |
| F3 | neuron-translator/src/llm.c:1101 | Buffers stack ~56 Ko (sample_token) | faible |
| F4 | neuron-translator/src/llm.c:1196 | Buffer stack 8 Ko (ctx) | faible |
| F5 | neuron-translator/src/llm.c:280 | Init déterministe des poids (info) | info |

**Aucune comparaison non constant-time de secret, aucun hachage tronqué, aucun buffer réellement non borné détecté.** Les findings sont de gravité faible/info : PRNG faible cantonné à un usage non cryptographique et empreinte stack élevée mais bornée dans le translator LLM.
