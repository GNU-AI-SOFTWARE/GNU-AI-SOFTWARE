# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>

# Phase 9.5 — Sovereignty

> **Acceptance criterion** (roadmap): `scripts/release.sh produces bit-identical artifacts`

## Objectives

1. **100 % GPLv3+** — every source file carries `SPDX-License-Identifier: GPL-3.0-or-later`
2. **Reproducible build** — two builds of the same commit produce the same SHA-256
3. **Internal mirrors** — no external network dependency in production
4. **SBOM** — Software Bill of Materials generated at each release

## 1. GPLv3+ license

Automatic check: `scripts/test_license.sh <repo>`

```bash
# Scan all repos
for d in /path/to/GNU-AI/*/; do
    scripts/test_license.sh "$d" || echo "VIOLATION in $d"
done
```

## 2. Reproducible build

```bash
# Two builds of the same commit = same sha256
scripts/reproducible-build.sh data-base-translator /tmp/b1.tar.gz
scripts/reproducible-build.sh data-base-translator /tmp/b2.tar.gz
sha256sum /tmp/b1.tar.gz /tmp/b2.tar.gz  # identical ✅
```

Mechanisms :
- `SOURCE_DATE_EPOCH` = date of the last git commit
- `git archive` (sorted order, no mtimes)
- `tar --sort=name --mtime=@$EPOCH --owner=0 --group=0`
- `gzip -n` (no timestamp in the gzip header)
- `LANG=C LC_ALL=C TZ=UTC`

Test: `scripts/test_reproducible.sh <repo>` (build twice, compare sha256)

## 3. SBOM (CycloneDX)

```bash
python3 scripts/generate-sbom.py data-base-translator sbom.json
```

Contains: each file + its SPDX license + its SHA-256.

## 4. Internal mirrors

See `deploy/mirrors/README.md` and `deploy/mirrors/deploy-mirrors.sh`.

- **Git**: bare mirrors of all GNU-AI repos
- **APT**: local Debian mirror (debmirror)
- **Releases**: tarballs + .sha256 + .sig + SBOM

## 5. Verifying a release

```bash
# 1. Verify the GPG signature
gpg --verify release.tar.gz.sig release.tar.gz

# 2. Verify the checksum
sha256sum -c release.tar.gz.sha256

# 3. Verify the SBOM (all files GPL)
python3 -c "import json; sbom=json.load(open('sbom.json')); \
    bad=[c for c in sbom['components'] if 'GPL' not in c['license']]; \
    print('VIOLATIONS:', bad) if bad else print('✅ All GPL')"

# 4. Rebuild and compare
scripts/reproducible-build.sh . /tmp/rebuild.tar.gz
sha256sum release.tar.gz /tmp/rebuild.tar.gz  # identical ✅
```

## Tests

| Test | Command | Criterion |
|------|----------|----------|
| License | `scripts/test_license.sh <repo>` | 0 GPL violations |
| Reproducibility | `scripts/test_reproducible.sh <repo>` | identical sha256 |
| SBOM | `python3 scripts/generate-sbom.py <repo> /tmp/sbom.json` | valid JSON, all licenses GPL |
