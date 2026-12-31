#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# publish-release.sh — phase 8.1: publish a signed release artifact.
#
# Builds releases/<repo>-v<VERSION>.tar.gz from the immutable git tag
# v<VERSION>, plus:
#   <artifact>.sha256   SHA-256 checksum (always)
#   <artifact>.sig      detached signature (only when RELEASE_KEY names
#                       an openssl private key; verified at ingestion
#                       with RELEASE_PUBKEY)
# and an index.json manifest listing all published releases.
#
# The publish directory is meant to be served over HTTP (e.g. through
# the /web httpfs translator) and ingested by scripts/ingest-release.py.
#
# Usage: scripts/publish-release.sh [repo-dir] [publish-dir]
# Env:   RELEASE_KEY=/path/to/release.key   (optional, enables .sig)
set -eu
REPO=${1:-$(pwd)}
OUT=${2:-$REPO/releases}
cd "$REPO"
[ -f VERSION ] || { echo "publish: no VERSION in $REPO" >&2; exit 2; }
V=$(cat VERSION)
TAG="v$V"
git rev-parse -q --verify "refs/tags/$TAG" >/dev/null \
    || { echo "publish: tag $TAG missing (cut it with scripts/release.sh)" >&2; exit 2; }
NAME=$(basename "$REPO")
ART="$NAME-$TAG.tar.gz"
mkdir -p "$OUT"
echo "publish: git archive $TAG -> $OUT/$ART"
git archive --format=tar.gz --prefix="$NAME-$TAG/" -o "$OUT/$ART" "$TAG"
cd "$OUT"
sha256sum "$ART" > "$ART.sha256"
if [ -n "${RELEASE_KEY:-}" ] && [ -f "$RELEASE_KEY" ]; then
    openssl dgst -sha256 -sign "$RELEASE_KEY" -out "$ART.sig" "$ART"
    echo "publish: signed $ART.sig"
else
    rm -f "$ART.sig"
fi
# manifest index.json: name, version, sha256, has_sig
# The read-modify-write of index.json is serialized with an exclusive
# flock (concurrent publishers would otherwise lose each other's
# updates), and the new manifest is written to a temp file then renamed
# over index.json so readers never see a half-written manifest.
(
    flock -n 9 || { echo "publish: another publisher holds $OUT/.index.json.lock" >&2; exit 3; }
    python3 - "$OUT" "$NAME" "$V" "$ART" <<'PYEOF'
import hashlib, json, os, sys
out, name, ver, art = sys.argv[1:5]
h = hashlib.sha256(open(os.path.join(out, art), 'rb').read()).hexdigest()
idx_path = os.path.join(out, 'index.json')
idx = {'releases': []}
if os.path.exists(idx_path):
    with open(idx_path) as f:
        idx = json.load(f)
entry = {'name': name, 'version': ver, 'artifact': art,
         'sha256': h, 'signed': os.path.exists(os.path.join(out, art + '.sig'))}
idx['releases'] = [r for r in idx['releases']
                   if not (r['name'] == name and r['version'] == ver)]
idx['releases'].append(entry)
idx['releases'].sort(key=lambda r: (r['name'], r['version']))
tmp_path = idx_path + '.tmp'
with open(tmp_path, 'w') as f:
    json.dump(idx, f, indent=2)
os.replace(tmp_path, idx_path)   # atomic on POSIX
print('publish: index.json updated (%d releases)' % len(idx['releases']))
PYEOF
) 9>"$OUT/.index.json.lock"
echo "publish: $OUT/$ART (+ .sha256$( [ -f "$ART.sig" ] && echo ' + .sig' ))"
