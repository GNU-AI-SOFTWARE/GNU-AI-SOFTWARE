#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
#
# Phase 9.5 — Reproducible build test.
#
# Builds the same repo TWICE with reproducible-build.sh and verifies
# the two tarballs have IDENTICAL sha256 (bit-identical artifacts).
#
# Usage: ./test_reproducible.sh <repo-dir>
# Exit 0 = reproducible, 1 = NOT reproducible, 77 = skip.

set -u

REPO="${1:-.}"
SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
BUILD_SCRIPT="$SCRIPT_DIR/reproducible-build.sh"

if [ ! -d "$REPO" ] || [ ! -x "$BUILD_SCRIPT" ]; then
    echo "test_reproducible: SKIP: missing $REPO or $BUILD_SCRIPT"
    exit 77
fi

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

echo "test_reproducible: building $REPO twice..."

# Build 1
"$BUILD_SCRIPT" "$REPO" "$TMP/build1.tar.gz" > "$TMP/build1.log" 2>&1 || {
    echo "test_reproducible: FAIL: first build failed"
    cat "$TMP/build1.log"
    exit 1
}
SHA1=$(sha256sum "$TMP/build1.tar.gz" | cut -d' ' -f1)

# Build 2 (after touching a file to change mtime — must NOT affect output)
touch "$REPO/README.md" 2>/dev/null || true
sleep 1

"$BUILD_SCRIPT" "$REPO" "$TMP/build2.tar.gz" > "$TMP/build2.log" 2>&1 || {
    echo "test_reproducible: FAIL: second build failed"
    cat "$TMP/build2.log"
    exit 1
}
SHA2=$(sha256sum "$TMP/build2.tar.gz" | cut -d' ' -f1)

echo "  build 1 sha256: $SHA1"
echo "  build 2 sha256: $SHA2"

if [ "$SHA1" = "$SHA2" ]; then
    echo "test_reproducible: OK — bit-identical artifacts ($SHA1)"
    exit 0
else
    echo "test_reproducible: FAIL — artifacts differ:"
    echo "  $SHA1 != $SHA2"
    echo "  (check for embedded timestamps, random ordering, unnormalized metadata)"
    exit 1
fi
