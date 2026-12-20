# Revue de code — Équipe Kernel (kernel-team)

**Projet** : GNU-AI-SOFTWARE
**Périmètre** : Dépôt `/home/claire/GNU-AI/hurd` (noyau GNU Hurd) et scripts VM `/home/claire/GNU-AI/inference-translator/hurd-vm/*.py`, `*.sh`
**Date** : 2026-12-21
**Focus** : Concurrence, appels système, C23, sécurité

---

## Synthèse

Le dépôt GNU Hurd est un noyau mature écrit en C (C89/C99 historique avec des extensions GNU). La base de code compte environ **1608 fichiers** `.c`/`.h` (hors code Linux embarqué dans `pfinet/linux-src`). L'architecture repose massivement sur :

- **Mach** pour la gestion des tâches, threads, ports et mémoire virtuelle ;
- **MIG** pour la génération des stubs RPC ;
- **pthread** (mutex, spinlocks, rwlocks, conditions) pour la concurrence intra-serveur ;
- **libports** comme couche d'abstraction des ports avec un mécanisme de *deferred deallocation* par générations (schéma quiescent à deux couleurs).

Les scripts VM (`hurd_vm.py`, `launch_inference.py`, `guest-inference.sh`, `guest-netfix.sh`, `inject-src.sh`) sont des outils d'orchestration Python 3 / Shell utilisés pour démarrer une VM QEMU headless, patcher une image disque Debian GNU/Hurd et y exécuter des scripts en série.

**Appréciation globale** : La qualité du code C est bonne dans l'ensemble (utilisation de `__atomic_*`, de `assert_backtrace`, de `reallocarray`). Les principaux risques identifiés concernent : (1) des fonctions de copie de chaînes non sûres (`strcpy`/`sprintf`) encore présentes dans des composants exposés (NFS, storeio, libps) ; (2) une gestion du verrou global `global_lock` dans le serveur `proc` qui libère le verrou pendant des RPC bloquants, ouvrant une fenêtre de race documentée mais délicate ; (3) des appels système Mach (`vm_allocate`, `vm_map`) dans le pager par défaut qui wrappent les syscalls sans validation renforcée ; (4) des scripts Python qui manipulent des mots de passe root et des images disque avec des commandes `subprocess` en liste (pas de `shell=True`, c'est bien) mais avec un contrôle d'erreurs parfois insuffisant.

**Nombre total de findings** : 14 (4 haute gravité, 6 moyenne, 4 faible).

---

## Findings

### 1. [HAUTE] Débordement de tampon potentiel — `strcpy` dans le cache de noms NFS
- **Fichier** : `nfs/name-cache.c:137`
- **Gravité** : Haute
- **Explication** : `enter_lookup_cache()` effectue `strcpy(c->name, name)` dans un buffer de taille fixe `CACHE_NAME_LEN` (100 octets, ligne 31). Une vérification `name_len > CACHE_NAME_LEN - 1` existe à la ligne 115 et semble protéger, **mais** la vérification et la copie ne sont pas atomiques : entre le `strlen(name)` (ligne 113) et le `strcpy` (ligne 137), le pointeur `name` pourrait théoriquement être modifié par un autre thread si la chaîne source n'est pas immutable. De plus, si `name_len == CACHE_NAME_LEN - 1`, le `strcpy` copie exactement `CACHE_NAME_LEN - 1` caractères + le `\0`, ce qui remplit le buffer — limite mais correct. Le risque réel est un `name` non terminé ou modifié concurremment.
- **Correctif** : Remplacer `strcpy(c->name, name)` par `memcpy(c->name, name, name_len); c->name[name_len] = '\0';` pour utiliser la longueur déjà validée, et s'assurer que `name` pointe vers une chaîne immutable pendant toute la durée de la fonction (ou copier sous le spinlock).

### 2. [HAUTE] Race condition sur le verrou global dans `proc` — libération pendant RPC bloquant
- **Fichier** : `proc/mgt.c:133` (`S_proc_reauthenticate`), `proc/mgt.c:225` (`S_proc_reauthenticate_reassign`), `proc/info.c` (multiples lignes : 141, 205, 421, 459, 661, 822, 858, 908)
- **Gravité** : Haute
- **Explication** : Le serveur `proc` utilise un **verrou global unique** `global_lock` (défini dans `proc/main.c:73`). Plusieurs routines RPC (notamment `S_proc_reauthenticate` et `S_proc_reauthenticate_reassign`) libèrent explicitement ce verrou (`pthread_mutex_unlock(&global_lock)`) avant d'effectuer un appel bloquant vers le serveur `auth` (`auth_server_authenticate`), puis le réacquièrent. Pendant cette fenêtre, un autre thread peut modifier l'état du processus `p` (par exemple `p->p_dead`, `p->p_id`). Le code tente de gérer cela avec des vérifications post-RPC (`if (p->p_dead) ... err = EAGAIN`), mais la fenêtre reste une source de bugs subtils : un autre thread peut appeler `complete_exit(p)` et libérer `p` pendant que le premier thread tient encore un pointeur. Le commentaire dans `S_proc_exception_raise` (mgt.c, ~ligne 380) reconnaît explicitement ce type de race comme non résolu ("XXX We have no secure knowledge...").
- **Correctif** : Remplacer le verrou global par un verrou par-processus (`p->p_lock`) ou un schéma de références + RCU. À défaut, prendre une référence forte sur `p` (`ports_port_ref`) avant de relâcher `global_lock`, et vérifier `p->p_dead` sous le verrou après réacquisition (déjà fait partiellement, mais le refcount doit être renforcé).

### 3. [HAUTE] `sprintf` non borné dans `nfs/ops.c` — génération de noms temporaires
- **Fichier** : `nfs/ops.c:1265` et `nfs/ops.c:1433`
- **Gravité** : Haute
- **Explication** : `sprintf(name, ".nfstmpgnu.%d", n++)` et `sprintf(newname, ".nfs%txgnu.%d", (ptrdiff_t)np, n++)` écrivent dans des buffers dont la taille n'est pas vérifiée. Bien que les formats soient courts, si `name`/`newname` pointent vers un buffer alloué trop juste (ex: pile allouée avec `alloca` ou buffer de taille `NAME_MAX`), un `ptrdiff_t` très grand pourrait dépasser. De plus, `n` est un compteur local qui peut théoriquement wrap.
- **Correctif** : Utiliser `snprintf(name, TAILLE_BUFFER, ".nfstmpgnu.%d", n++)` avec une taille explicite, ou allouer dynamiquement avec `asprintf`.

### 4. [HAUTE] Mot de passe root en clair passé en argument de ligne de commande — scripts VM
- **Fichier** : `inference-translator/hurd-vm/hurd_vm.py:156-160` (`patch_root_password`), `hurd_vm.py:444` (option `--root-pass`)
- **Gravité** : Haute
- **Explication** : Le mot de passe root est passé via l'option CLI `--root-pass PASSWORD` et transmis à `openssl passwd -6 <password>` ou `mkpasswd -m sha-512 <password>` en argument de processus. Sur un système multi-utilisateur, tout utilisateur local peut voir cet argument via `ps` ou `/proc/<pid>/cmdline` pendant l'exécution. De plus, le mot de passe transite en clair dans la mémoire du processus Python et dans les arguments de `subprocess.run`.
- **Correctif** : Lire le mot de passe depuis une variable d'environnement (`HURD_VM_ROOT_PASS`) ou depuis un fichier protégé (mode 0600), et utiliser l'entrée stdin d'`openssl`/`mkpasswd` (`openssl passwd -6 -stdin`) plutôt que l'argument. Ne jamais logger la valeur.

### 5. [MOYENNE] `strcpy`/`strcat` sur buffer alloca — délégation de traduction
- **Fichier** : `libfshelp/delegate.c:42-44`
- **Gravité** : Moyenne
- **Explication** : `char *buf = alloca(strlen(argv[0]) + sizeof(_SERVERS)); strcpy(buf, _SERVERS); strcat(buf, argv[0]);` — le calcul `strlen(argv[0]) + sizeof(_SERVERS)` inclut l'octet nul de `_SERVERS` (via `sizeof`), donc la taille est correcte (`sizeof(_SERVERS)` = longueur + 1). Cependant, `alloca` avec une taille importante (nom de programme très long) peut causer un débordement de pile. De plus, `strcpy`/`strcat` sont des fonctions dangereuses si la taille est mal calculée.
- **Correctif** : Utiliser `asprintf(&buf, "%s%s", _SERVERS, argv[0])` et `free(buf)` après usage, ou `snprintf` avec taille explicite.

### 6. [MOYENNE] `strcpy` dans `storeio/storeio.c:955` — copie de nom de répertoire
- **Fichier** : `storeio/storeio.c:955`
- **Gravité** : Moyenne
- **Explication** : `strcpy(*data + DIRENT_NAME_OFFS, name)` copie un nom de fichier dans un buffer alloué dynamiquement. Si `name` dépasse la taille allouée pour l'entrée de répertoire (basée sur une estimation), débordement. Le code alentour doit garantir que `name` tient, mais aucune assertion visible.
- **Correctif** : Utiliser `strncpy` avec la taille restante, ou `memcpy` avec `strlen(name)+1` après vérification explicite que cela tient dans le buffer alloué.

### 7. [MOYENNE] `sprintf` dans `libstore/kids.c:305` — concaténation de noms de stores
- **Fichier** : `libstore/kids.c:305`
- **Gravité** : Moyenne
- **Explication** : `sprintf(p, "%c%s:%s", *s, kids[k]->class->name, kids[k]->name)` écrit dans un buffer pointé par `p`. La taille du buffer dépend de l'allocation appelante ; si la somme des longueurs dépasse, débordement. Aucun `snprintf`.
- **Correctif** : Passer la taille restante du buffer et utiliser `snprintf(p, taille, ...)`.

### 8. [MOYENNE] `sprintf` dans `libftpconn/unix.c:233,244` — construction de requêtes FTP
- **Fichier** : `libftpconn/unix.c:233` et `libftpconn/unix.c:244`
- **Gravité** : Moyenne
- **Explication** : `sprintf(req, "%s %s%s", flags, dirn, ...)` et `sprintf(req, "%s %s%s", flags, ...)` — `req` est un buffer de taille fixe dont la taille totale peut dépasser si `dirn` ou `name` sont longs (contrôlés par l'utilisateur distant dans certains cas).
- **Correctif** : Utiliser `snprintf(req, taille_req, ...)`.

### 9. [MOYENNE] `sprintf` multiples dans `libps/spec.c` — formatage de sortie `ps`
- **Fichier** : `libps/spec.c:435, 466, 468, 482, 484, 486, 511, 616, 781`
- **Gravité** : Moyenne
- **Explication** : Neuf appels `sprintf` dans un seul fichier, écrivant dans des buffers `buf` de taille fixe. Bien que les formats soient simples (entiers, flottants), un `buf` trop petit (défini par l'appelant) causerait un débordement. `sprintf(buf, "%.*f", ABS(width) - 3, perc)` (ligne 484) : si `width` est négatif, `ABS(width) - 3` peut être négatif, ce qui pour `%.*f` signifie "précision non spécifiée" — comportement indéfini selon les implémentations.
- **Correctif** : Remplacer tous les `sprintf` par `snprintf(buf, TAILLE, ...)` et valider `width >= 3` avant le calcul de précision.

### 10. [MOYENNE] Fuite de descripteur de port Mach potentielle — `defpager/defpager.c:81`
- **Fichier** : `defpager/defpager.c:81` (`pager_read_page`)
- **Gravité** : Moyenne
- **Explication** : `vm_allocate(mach_task_self(), buf, vm_page_size, 1)` alloue une page dans l'espace du pager. Si `store_read` échoue ensuite (ligne 88-92), la page allouée est désallouée avec `munmap` — mais `munmap` n'est pas l'inverse de `vm_allocate` sur Mach ! Sur Hurd, `vm_allocate` est un appel Mach, et `munmap` est un appel POSIX qui peut ne pas libérer correctement une région allouée via `vm_allocate`. Cela peut causer une fuite de mémoire virtuelle dans le pager.
- **Correctif** : Utiliser `vm_deallocate(mach_task_self(), *buf, vm_page_size)` à la place de `munmap` pour libérer une région allouée par `vm_allocate`.

### 11. [MOYENNE] Appels `strcpy` dans `sutils/clookup.c:122` et `libstore/argp.c:156`
- **Fichier** : `sutils/clookup.c:122`, `libstore/argp.c:156`
- **Gravité** : Moyenne
- **Explication** : `strcpy(retry_name + rtn_len, tail)` et `strcpy(end + parsed->names_len, ")")` — copies sans vérification de taille. Dans `clookup.c`, `retry_name` est alloué avec une taille calculée ; si `tail` est plus long que prévu, débordement. Dans `argp.c:156`, la copie de `")"` (2 octets) dans `end + parsed->names_len` suppose qu'il reste au moins 2 octets dans le buffer — non vérifié.
- **Correctif** : Utiliser `memcpy` avec longueur explicite ou `snprintf` avec taille restante.

### 12. [FAIBLE] Absence de constructions C23 — pas de `nullptr`, `constexpr`, `[[nodiscard]]`, `typeof_unqual`
- **Fichier** : Ensemble du dépôt (ex: `defpager/defpager.c`, `libports/manage-multithread.c`, `proc/mgt.c`)
- **Gravité** : Faible
- **Explication** : Le code utilise exclusivement `NULL`, `0` pour les booléens (`boolean_t` de Mach), et des macros C89/C99. Aucun usage de `nullptr`, `constexpr`, `static_assert` (C23), `[[nodiscard]]`, `[[maybe_unused]]`, `typeof_unqual`, ou `auto` (inférence de type C23). Le compilateur cible reste C99/C11 avec extensions GNU. C23 apporterait `nullptr` (évite les confusions `0`/`NULL`/pointeur), `static_assert` (remplace certaines macros `assert`), et `[[nodiscard]]` pour les fonctions dont le retour doit être vérifié (ex: `vm_allocate`, `pthread_mutex_lock`).
- **Correctif** : Migration progressive vers C23 : remplacer `NULL` par `nullptr`, ajouter `[[nodiscard]]` sur les wrappers de syscalls critiques, utiliser `static_assert` pour les invariants de taille de structures. Compiler avec `-std=c23` (GCC 14+/Clang 18+) une fois la base nettoyée.

### 13. [FAIBLE] `alloca` avec taille non bornée — risque de débordement de pile
- **Fichier** : `libstore/remap.c:117`, `sutils/fstab.c:205`, `sutils/clookup.c:64,137,146`, `libfshelp/set-options.c:39`
- **Gravité** : Faible
- **Explication** : Plusieurs appels `alloca()` avec des tailles dérivées de chaînes utilisateur (`strlen(program) + 1`, `num_uids * sizeof(uid_t)`). Si `num_uids` est très grand (attaque par entrée utilisateur), `alloca` peut allouer une grande région sur la pile et causer un débordement (stack overflow). `libfshelp/delegate.c:42` est mieux car la taille est `strlen(argv[0]) + sizeof(_SERVERS)`.
- **Correctif** : Remplacer `alloca` par `malloc`/`calloc` avec libération explicite, ou borner la taille (`if (taille > STACK_LIMIT) return ENOMEM;`).

### 14. [FAIBLE] Gestion d'erreurs `debugfs` dans les scripts VM — `debugfs` retourne 0 même en échec
- **Fichier** : `inference-translator/hurd-vm/hurd_vm.py:297-310` (vérifié manuellement), `inject-src.sh:58-60`
- **Gravité** : Faible
- **Explication** : Le commentaire dans `hurd_vm.py` (ligne ~300) indique que `debugfs` retourne toujours 0 même quand une commande échoue, d'où la vérification manuelle avec `debugfs -R "cat ..."`. C'est correctement géré dans `hurd_vm.py` mais dans `inject-src.sh:58-60`, le `debugfs -w -R "write ..."` n'est pas suivi d'une vérification de lecture, contrairement à `hurd_vm.py`. Si le write échoue silencieusement, le fichier injecté sera absent ou corrompu sans détection.
- **Correctif** : Dans `inject-src.sh`, après le `debugfs -w -R "write ..."`, ajouter une vérification `debugfs -R "cat /root/$(basename "$file")" "$part"` et comparer la taille ou un hash.

---

## Recommandations générales

1. **Sécurité des chaînes** : Lancer une campagne de remplacement systématique de `strcpy`/`strcat`/`sprintf` par `strncpy`/`strlcat`/`snprintf` (ou `memcpy` avec longueur explicite) dans tout le dépôt hors `linux-src`. Utiliser des outils comme `semgrep` avec les règles `c.lang.security.auditstrcpy.*`.

2. **Concurrence dans `proc`** : Le verrou global `global_lock` est un goulot d'étranglement et une source de races. Envisager un verrou par processus ou un schéma RCU pour réduire la fenêtre de libération pendant les RPC.

3. **C23** : Adopter progressivement C23 (`-std=c23`) : `nullptr`, `static_assert`, `[[nodiscard]]`, `typeof_unqual`. Cible : GCC 14+ / Clang 18+.

4. **Appels système Mach** : Auditer tous les wrappers `__wrap___syscall_*` dans `defpager/wiring.c` pour s'assurer qu'aucune validation d'adresse utilisateur n'est contournée. Le `wire_segment` appelé après `vm_allocate`/`vm_map` doit vérifier que l'adresse retournée est dans l'espace utilisateur.

5. **Scripts VM** : Ne jamais passer de secrets (mots de passe) en arguments CLI. Utiliser des variables d'environnement ou des fichiers 0600. Ajouter des vérifications post-écriture systématiques après chaque `debugfs -w`.

6. **Mémoire virtuelle** : Dans `defpager.c`, remplacer `munmap` par `vm_deallocate` pour libérer les pages allouées par `vm_allocate` (cohérence Mach/POSIX).

---

*Rapport généré par l'équipe kernel (kernel-team) — GNU-AI-SOFTWARE. Aucun fichier de code n'a été modifié.*
