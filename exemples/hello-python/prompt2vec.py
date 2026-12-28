#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
"""prompt2vec.py — vectorise un prompt texte en vecteur d'entrée pour
GNU AI (même histogramme d'octets normalisé que scripts/make-training-cache.py).

Usage:
  python3 prompt2vec.py "ecris un hello world en python" 10
  -> [0.083, 0.167, ...]
"""
import json
import sys


def text_to_vec(text, n):
    buckets = [0] * 256
    data = text.encode("utf-8", "replace")
    for b in data:
        buckets[b] += 1
    total = len(data)
    if total == 0:
        return [0.0] * n
    return [sum(buckets[(i * 256) // n:min(((i + 1) * 256) // n or ((i * 256) // n + 1), 256)]) / total
            for i in range(n)]


if __name__ == "__main__":
    text = sys.argv[1] if len(sys.argv) > 1 else "ecris un hello world en python"
    n = int(sys.argv[2]) if len(sys.argv) > 2 else 10
    print(json.dumps(text_to_vec(text, n)))
