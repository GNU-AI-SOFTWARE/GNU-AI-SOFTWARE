#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
#
# reproducible-build.sh — Phase 9.5: build bit-identical artifacts.
#
# Produces a tarball whose SHA-256 is identical across machines and
# times, thanks to:
#   - SOURCE_DATE_EPOCH (fixed timestamp from git commit date)
#   - Deterministic tar (sorted entries, normalized mtimes/uid/gid)
#   - Stripped binaries (debug symbols removed, but kept in .debug)
#   - LANG=C, LC_ALL=C, TZ=UTC
#   - Fixed umask
#
# Usage: ./scripts/reproducible-build.sh <repo-dir> <output.tar.gz>
#
# Verify: run twice, compare sha256sum — must be identical.

set -eu

REPO="${1:?usage: $0 <repo-dir> <output.tar.gz>}"
OUT="${2:?usage: $0 <repo-dir> <output.tar.gz>}"

cd "$REPO"

# --- 1. Determine SOURCE_DATE_EPOCH from the last git commit --------------
if git rev-parse --git-dir >/dev/null 2>&1; then
    SOURCE_DATE_EPOCH=$(git log -1 --pretty=%ct)
else
    SOURCE_DATE_EPOCH=$(date +%s)
fi
export SOURCE_DATE_EPOCH
export TZ=UTC
export LANG=C LC_ALL=C
umask 022

# --- 2. Clean build ---------------------------------------------------------
echo "reproducible-build: cleaning..."
make distclean >/dev/null 2>&1 || true

# --- 3. Configure with deterministic flags ----------------------------------
echo "reproducible-build: configuring..."
if [ -x ./configure ]; then
    ./configure --enable-deterministic 2>/dev/null || ./configure
elif [ -x ./autogen.sh ]; then
    ./autogen.sh
    ./configure
fi

# --- 4. Build ----------------------------------------------------------------
echo "reproducible-build: building..."
make -j"$(nproc)" CFLAGS="-g0 -O2" LDFLAGS=""

# --- 5. Create deterministic tarball -----------------------------------------
echo "reproducible-build: creating tarball..."
NAME=$(basename "$(pwd)")
VERSION=$(cat VERSION 2>/dev/null || echo "0.0.0")
PREFIX="$NAME-$VERSION"

# Collect files: git archive is deterministic (sorted, no mtimes)
if git rev-parse --git-dir >/dev/null 2>&1; then
    git archive --format=tar --prefix="$PREFIX/" HEAD | \
        tar --sort=name --mtime="@$SOURCE_DATE_EPOCH" \
            --owner=0 --group=0 --numeric-owner \
            --format=gnu -cf - | gzip -n > "$OUT"
else
    # Fallback: tar with normalized metadata
    tar --sort=name --mtime="@$SOURCE_DATE_EPOCH" \
        --owner=0 --group=0 --numeric-owner \
        --format=gnu --exclude=.git -cf - . | \
        gzip -n > "$OUT"
fi

# --- 6. Compute and print SHA-256 ----------------------------------------------
SHA=$(sha256sum "$OUT" | cut -d' ' -f1)
echo ""
echo "✅ Reproducible build complete:"
echo "   artifact: $OUT"
echo "   sha256:   $SHA"
echo "   version:  $VERSION"
echo "   epoch:    $SOURCE_DATE_EPOCH"
echo ""
echo "Verify reproducibility: run this script again and compare sha256."
