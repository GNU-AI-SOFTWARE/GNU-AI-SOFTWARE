#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
#
# check-exec-bits.sh — guard against the "missing +x" bug: any tracked
# file that starts with a shebang (#!) MUST be mode 100755 in the git
# index, otherwise `make check` fails with a confusing exit 126
# ("Permission denied") instead of running the test.
#
# usage: scripts/check-exec-bits.sh [repo-root ...]
#   default: every repo under the parent directory of this script

set -u
HERE=$(cd "$(dirname "$0")/.." && pwd)
FAIL=0

check_repo() {
    repo=$1
    [ -d "$repo/.git" ] || return 0
    # list shebang files still in mode 100644 in this repo
    bad=$(cd "$repo" && git ls-files -s | while read -r mode _hash _stage f; do
        [ "$mode" = "100644" ] || continue
        head -c 2 "$f" 2>/dev/null | grep -q '#!' || continue
        echo "$f"
    done)
    if [ -n "$bad" ]; then
        printf '%s\n' "$bad" | while read -r f; do
            echo "FAIL: $repo/$f has a shebang but is mode 100644 (fix: git update-index --chmod=+x $f)"
        done
        FAIL=1
    fi
}

if [ $# -gt 0 ]; then
    for r in "$@"; do check_repo "$r"; done
else
    for r in "$HERE"/*/; do check_repo "${r%/}"; done
fi

if [ "$FAIL" != 0 ]; then
    exit 1
fi
echo "check-exec-bits: OK (all shebang files are 100755)"
exit 0
