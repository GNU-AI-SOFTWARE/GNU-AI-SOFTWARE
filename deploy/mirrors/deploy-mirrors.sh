#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
#
# deploy-mirrors.sh — Phase 9.5: populate internal mirrors.
#
# Run ONCE on mirror.internal (with internet access), then all data
# center nodes sync from mirror.internal only (air-gapped operation).
#
# Usage: sudo ./deploy-mirrors.sh [mirror-root]  (default /srv/mirrors)

set -eu

ROOT="${1:-/srv/mirrors}"
ORG="GNU-AI-SOFTWARE"

mkdir -p "$ROOT/git" "$ROOT/releases" "$ROOT/debian"

echo "deploy-mirrors: mirroring git repos from github.com/$ORG..."
REPOS="data-base-translator httpfs-translator orchestrator-translator
       neuron-translator inference-translator GNU-AI-SOFTWARE
       mistral-vm-debian-hurd"

for repo in $REPOS; do
    dest="$ROOT/git/$repo.git"
    if [ -d "$dest" ]; then
        echo "  updating $repo..."
        git -C "$dest" remote update 2>/dev/null || true
    else
        echo "  cloning $repo..."
        git clone --mirror "https://github.com/$ORG/$repo.git" "$dest"
    fi
done

echo ""
echo "✅ Git mirrors ready at $ROOT/git/"
echo ""
echo "Client configuration (~/.gitconfig on each node) — HTTPS ONLY:"
echo "  [url \"https://mirror.internal/git/\"]"
echo "      insteadOf = https://github.com/$ORG/"
echo "  [url \"https://mirror.internal/git/\"]"
echo "      insteadOf = git@github.com:$ORG:"
echo "(never rewrite to plain http://: the mirror carries signed"
echo " releases and an unauthenticated transport would let a"
echo " man-in-the-middle substitute them)"
echo ""
echo "Next: configure APT mirror (debmirror over https) and release artifact sync."
