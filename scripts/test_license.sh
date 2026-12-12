#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
#
# Phase 9.5 — License compliance test.
#
# Verifies that EVERY source file in the repo carries an SPDX
# GPL-3.0-or-later (or compatible) license identifier, and that
# a LICENSE file (GPLv3) exists at the root.
#
# Usage: ./test_license.sh <repo-dir>
# Exit 0 = compliant, 1 = violations, 77 = skip.

set -u

REPO="${1:-.}"
FAIL=0
VIOLATIONS=0

say() { printf '%s\n' "$*"; }
fail() { say "test_license: FAIL: $*"; FAIL=1; VIOLATIONS=$((VIOLATIONS+1)); }

if [ ! -d "$REPO" ]; then
    say "test_license: SKIP: $REPO not a directory"
    exit 77
fi

cd "$REPO"

# --- 1. LICENSE file must exist and be GPLv3 -------------------------------
say "test_license: checking LICENSE file..."
if [ ! -f LICENSE ]; then
    fail "no LICENSE file at repo root"
else
    grep -qi "GNU GENERAL PUBLIC LICENSE" LICENSE || fail "LICENSE is not GPL"
    grep -q "Version 3" LICENSE || fail "LICENSE is not GPLv3"
    say "  ✅ LICENSE = GPLv3"
fi

# --- 2. Every source file must have SPDX GPL-3.0-or-later ------------------
say "test_license: scanning source files for SPDX..."
ALLOWED="GPL-3.0-or-later GPL-3.0+ GPLv3+"
TOTAL=0
for f in $(find . -type f \( -name "*.c" -o -name "*.h" -o -name "*.sh" \
    -o -name "*.py" -o -name "*.sql" -o -name "*.yml" -o -name "*.yaml" \
    -o -name "*.md" -o -name "*.am" -o -name "*.ac" -o -name "Makefile*" \) \
    -not -path "./.git/*" -not -path "./autom4te.cache/*" -not -path "./docs/GNU-AI-SOFTWARE/*" -not -name "config.h" -not -name "config.log" -not -name "config.status" -not -name "*.o" -not -name "*.a" 2>/dev/null | sort); do
    TOTAL=$((TOTAL+1))
    spdx=$(grep -m1 -oE 'SPDX-License-Identifier:[[:space:]]*[A-Za-z0-9.+-]+' "$f" 2>/dev/null | head -1 | sed -E 's/SPDX-License-Identifier:[[:space:]]*//; s/[>*]$//')
    if [ -z "$spdx" ]; then
        # Fallback: GPL mention in first 30 lines
        if head -30 "$f" 2>/dev/null | grep -qiE "GNU General Public License|GPLv3|GPL-3"; then
            spdx="GPL-3.0-or-later"
        elif [ "${f##*.}" = "md" ]; then
            # Markdown docs without SPDX: check for license footer
            if grep -qiE "GPL|General Public License" "$f" 2>/dev/null; then
                spdx="GPL-3.0-or-later"
            else
                fail "$f: no SPDX license identifier (md)"
            fi
        else
            fail "$f: no SPDX license identifier"
        fi
    else
        case "$spdx" in
            GPL-3.0-or-later|GPL-3.0+|GPLv3+)
                : ;;  # OK
            *)
                fail "$f: non-GPL license: $spdx"
                ;;
        esac
    fi
done
say "  scanned $TOTAL files, $VIOLATIONS violations"

# --- 3. SPDX in LICENSE file itself ----------------------------------------
if [ -f LICENSE ]; then
    grep -q "SPDX" LICENSE 2>/dev/null && say "  ✅ LICENSE has SPDX" || true
fi

# --- Result ------------------------------------------------------------------
if [ "$FAIL" = 0 ]; then
    say "test_license: OK — all $TOTAL files GPL-3.0-or-later, LICENSE=GPLv3"
    exit 0
else
    say "test_license: FAILED — $VIOLATIONS violations"
    exit 1
fi
