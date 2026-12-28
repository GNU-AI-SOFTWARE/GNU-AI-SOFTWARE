<!--
SPDX-License-Identifier: GPL-3.0-or-later
SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
-->

<img width="1810" height="630" alt="splash-header-1" src="https://github.com/user-attachments/assets/762cca5d-51fc-41a3-9909-1655fd156e0b" />

## Documentation

- **[HOWTO — Scripting GNU AI in Scheme and training the model](docs/HOWTO-scheme-scripting.md)**
  node/S-expression protocol, `gnuai.scm` client, `status`/`run`/`result`/`spec`/`agents` commands,
  HuggingFace → PostgreSQL → `.nn` training, tests on the Hurd VM, troubleshooting.
- Runnable examples: `examples/hello-python/`, `examples/python-two-functions/`, `examples/h2o-hydrogen/`.
- Embedded ANSI Common Lisp standard: `docs/standards/common-lisp/` (queryable via `(spec "common-lisp")`).

## Repository layout

```
GNU-AI-SOFTWARE/
├── .opencode/agents/     OpenCode agent prompts (kernel-team, offensive-team,
│                         pqc-team, verification-team, scheme-teacher, ...)
│                         (path fixed: the OpenCode/Vibe tooling reads it here)
├── .opencore/            OpenCore mirrors of the agents + reviews, tests,
│                         loadtest reports
├── agents/               Agent registries: agents-registry.json (72 agents),
│                         lechat-agents.json (30 Le Chat personas)
├── docs/                 Guides: HOWTO, VM, benchmarks, roadmap, standards/
├── examples/             Runnable Scheme/Python examples against /orchestrate
├── scripts/              Install, deploy, HuggingFace ingest, training,
│                         release and SBOM tooling
├── src/                  Small C utilities (debuglog)
├── deploy/               Deployment configs (mirrors, prometheus)
├── benchmarks/           Load-test harness and results
├── models/               Trained model snapshots (model-hf-*.nn)
├── LICENSE               GPL-3.0-or-later
└── VERSION               Current release version
```

The sibling repositories of the GNU-AI-SOFTWARE organization hold the Hurd
translators (`orchestrator-translator`, `data-base-translator`,
`inference-translator`, `neuron-translator`, `httpfs-translator`,
`agent-translator`) and the kernel modules (`GNU-Linux`).
