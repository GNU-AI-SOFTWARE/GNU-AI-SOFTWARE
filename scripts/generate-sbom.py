#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
#
# generate-sbom.py — Phase 9.5: Software Bill of Materials (SBOM).
#
# Scans a repository and produces a CycloneDX-compatible SBOM in JSON,
# listing every source file with its SPDX license, plus system deps.
#
# Usage: python3 scripts/generate-sbom.py <repo-dir> [output.json]

import json
import os
import re
import sys
import hashlib
from datetime import datetime, timezone

def spdx_of(path):
    """Extract SPDX license from a file's header."""
    try:
        with open(path, 'r', errors='replace') as f:
            head = f.read(2048)
        m = re.search(r'SPDX-License-Identifier:\s*([^\s*]+)', head)
        if m:
            return m.group(1)
    except OSError:
        pass
    return "NOASSERTION"

def sha256_of(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        for chunk in iter(lambda: f.read(8192), b''):
            h.update(chunk)
    return h.hexdigest()

def scan_repo(repo):
    components = []
    extensions = {'.c', '.h', '.sh', '.py', '.sql', '.yml', '.yaml', '.md', '.am', '.ac'}
    for root, dirs, files in os.walk(repo):
        dirs[:] = [d for d in dirs if d not in ('.git', 'node_modules', '__pycache__', 'autom4te.cache')]
        for fn in sorted(files):
            ext = os.path.splitext(fn)[1].lower()
            if ext in extensions:
                path = os.path.join(root, fn)
                rel = os.path.relpath(path, repo)
                components.append({
                    "type": "file",
                    "name": rel,
                    "license": spdx_of(path),
                    "hashes": [{"alg": "SHA-256", "content": sha256_of(path)}],
                    "size": os.path.getsize(path),
                })
    return components

def main():
    repo = sys.argv[1] if len(sys.argv) > 1 else "."
    out = sys.argv[2] if len(sys.argv) > 2 else "sbom.json"
    name = os.path.basename(os.path.abspath(repo))

    # Try to get version
    version = "0.0.0"
    vfile = os.path.join(repo, "VERSION")
    if os.path.exists(vfile):
        version = open(vfile).read().strip()

    # Try git commit
    serial = None
    try:
        import subprocess
        commit = subprocess.check_output(
            ["git", "-C", repo, "rev-parse", "HEAD"], text=True).strip()
        serial = f"urn:uuid:{commit}"
    except Exception:
        serial = f"urn:uuid:{datetime.now(timezone.utc).isoformat()}"

    components = scan_repo(repo)

    # License summary
    licenses = {}
    for c in components:
        lic = c["license"]
        licenses[lic] = licenses.get(lic, 0) + 1

    sbom = {
        "bomFormat": "CycloneDX",
        "specVersion": "1.5",
        "serialNumber": serial,
        "version": 1,
        "metadata": {
            "timestamp": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
            "component": {
                "type": "application",
                "name": name,
                "version": version,
                "licenses": [{"license": {"id": k}} for k in sorted(licenses.keys())],
            },
            "properties": [
                {"name": "gnuai:license-summary", "value": json.dumps(licenses)},
                {"name": "gnuai:file-count", "value": str(len(components))},
            ],
        },
        "components": components,
    }

    with open(out, 'w') as f:
        json.dump(sbom, f, indent=2)

    print(f"✅ SBOM generated: {out}")
    print(f"   components: {len(components)} files")
    print(f"   licenses:   {licenses}")
    print(f"   sha256:     {sha256_of(out)}")

if __name__ == "__main__":
    main()
