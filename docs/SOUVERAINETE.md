# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>

# Phase 9.5 — Souveraineté (Sovereignty)

> **Acceptance criterion** (feuille de route): `scripts/release.sh produit des artefacts bit-identiques`

## Objectifs

1. **100 % GPLv3+** — chaque fichier source porte `SPDX-License-Identifier: GPL-3.0-or-later`
2. **Build reproductible** — deux builds du même commit produisent le même SHA-256
3. **Miroirs internes** — aucune dépendance réseau externe en production
4. **SBOM** — Software Bill of Materials généré à chaque release

## 1. Licence GPLv3+

Vérification automatique : `scripts/test_license.sh <repo>`

```bash
# Scan tous les dépôts
for d in /path/to/GNU-AI/*/; do
    scripts/test_license.sh "$d" || echo "VIOLATION in $d"
done
```

## 2. Build reproductible

```bash
# Deux builds du même commit = même sha256
scripts/reproducible-build.sh data-base-translator /tmp/b1.tar.gz
scripts/reproducible-build.sh data-base-translator /tmp/b2.tar.gz
sha256sum /tmp/b1.tar.gz /tmp/b2.tar.gz  # identique ✅
```

Mécanismes :
- `SOURCE_DATE_EPOCH` = date du dernier commit git
- `git archive` (ordre trié, pas de mtimes)
- `tar --sort=name --mtime=@$EPOCH --owner=0 --group=0`
- `gzip -n` (pas de timestamp dans l'en-tête gzip)
- `LANG=C LC_ALL=C TZ=UTC`

Test : `scripts/test_reproducible.sh <repo>` (build twice, compare sha256)

## 3. SBOM (CycloneDX)

```bash
python3 scripts/generate-sbom.py data-base-translator sbom.json
```

Contient : chaque fichier + son license SPDX + son SHA-256.

## 4. Miroirs internes

Voir `deploy/mirrors/README.md` et `deploy/mirrors/deploy-mirrors.sh`.

- **Git** : miroirs bare de tous les repos GNU-AI
- **APT** : miroir Debian local (debmirror)
- **Releases** : tarballs + .sha256 + .sig + SBOM

## 5. Vérification d'une release

```bash
# 1. Vérifier la signature GPG
gpg --verify release.tar.gz.sig release.tar.gz

# 2. Vérifier le checksum
sha256sum -c release.tar.gz.sha256

# 3. Vérifier le SBOM (tous les fichiers GPL)
python3 -c "import json; sbom=json.load(open('sbom.json')); \
    bad=[c for c in sbom['components'] if 'GPL' not in c['license']]; \
    print('VIOLATIONS:', bad) if bad else print('✅ All GPL')"

# 4. Rebuild et comparer
scripts/reproducible-build.sh . /tmp/rebuild.tar.gz
sha256sum release.tar.gz /tmp/rebuild.tar.gz  # identique ✅
```

## Tests

| Test | Commande | Critère |
|------|----------|---------|
| License | `scripts/test_license.sh <repo>` | 0 violation GPL |
| Reproductibilité | `scripts/test_reproducible.sh <repo>` | sha256 identique |
| SBOM | `python3 scripts/generate-sbom.py <repo> /tmp/sbom.json` | JSON valide, toutes licences GPL |
