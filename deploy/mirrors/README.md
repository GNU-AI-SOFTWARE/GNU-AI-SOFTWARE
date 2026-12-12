# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
#
# Phase 9.5 — Internal mirrors configuration (souveraineté).
#
# All external dependencies are mirrored internally so the data center
# can build and run with ZERO external network access.
#
# Mirrors:
#   - APT packages (Debian GNU/Hurd)
#   - Git repositories (all GNU-AI repos + dependencies)
#   - Python packages (PyPI subset)
#   - Release artifacts (tarballs, SBOMs, signatures)

# =====================================================================
# APT mirror (Debian packages) — apt-mirror or debmirror
# =====================================================================
# /etc/apt-mirror/mirror.list:
#   deb http://deb.debian.org/debian trixie main contrib non-free
#   deb http://deb.debian.org/debian-security trixie-security main
#
# /etc/apt/sources.list.d/gnuai-local.list:
#   deb [trusted=yes] http://mirror.internal/debian trixie main
#   deb [trusted=yes] http://mirror.internal/debian-security trixie-security main

# =====================================================================
# Git mirror — all GNU-AI repos + key dependencies
# =====================================================================
# Bare mirrors on mirror.internal:
#   git clone --mirror https://github.com/GNU-AI-SOFTWARE/data-base-translator.git
#   git clone --mirror https://github.com/GNU-AI-SOFTWARE/httpfs-translator.git
#   ... (all repos)
#
# Client config (~/.gitconfig):
#   [url "http://mirror.internal/git/"]
#       insteadOf = https://github.com/
#   [url "http://mirror.internal/git/"]
#       insteadOf = git@github.com:

# =====================================================================
# Release artifacts mirror
# =====================================================================
# All release tarballs + SBOMs + signatures stored on mirror.internal:
#   /srv/mirrors/gnuai/releases/<repo>/vX.Y.Z/<artifact>.tar.gz
#   /srv/mirrors/gnuai/releases/<repo>/vX.Y.Z/<artifact>.tar.gz.sha256
#   /srv/mirrors/gnuai/releases/<repo>/vX.Y.Z/<artifact>.tar.gz.sig
#   /srv/mirrors/gnuai/releases/<repo>/vX.Y.Z/sbom.json
#
# Verification before use:
#   sha256sum -c <artifact>.tar.gz.sha256
#   gpg --verify <artifact>.tar.gz.sig <artifact>.tar.gz

# =====================================================================
# Setup script: deploy-mirrors.sh
# =====================================================================
# Run on mirror.internal to populate the mirrors from upstream once,
# then the data center nodes sync from mirror.internal only.
