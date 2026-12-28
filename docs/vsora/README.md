<!--
SPDX-License-Identifier: GPL-3.0-or-later
SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
-->

# Vsora documents (Jotunn8 / AD1028)

Reserved location for the **Jotunn8 datasheet** and any
technical documentation received from VSORA (Meudon-la-Forêt).

## Status

- Request made to VSORA (« Download Datasheet » form at
  https://vsora.com/jotunn8/ , or direct contact press@vsora.com).
- **Pending receipt.** On receipt, file here :
  - `jotunn8-datasheet.pdf` — official Jotunn8 datasheet ;
  - possibly `sdk-doc/` — SDK/toolchain documentation (generally
    under NDA, do **not** publish if the license forbids it).

## Provenance to fill in on receipt

| Field | Value |
|---|---|
| Source (URL or contact) | pending |
| Date of receipt | pending |
| License / redistribution conditions | to check before any PDF commit |
| Document version | pending |

> Rule: only commit the PDF if its license allows public
> redistribution (GPLv3+ repo). Otherwise, keep the PDF out of the repo and only
> commit here this provenance sheet + the public link.

## Already known public references

- Product page: https://vsora.com/jotunn8/ (datasheet behind the form)
- Figures relayed by the press: 3 200 TFLOPS fp8, 288 GB HBM3e
  (~8 TB/s), 5 nm TSMC, 2.5D packaging (8 compute chiplets + 8
  HBM3e chiplets), PCIe Gen5 ; Ymir 4U server (8x Jotunn8, 25.6 PFLOPS, 2.3 TB,
  9 kW) ; Gustav rack (205 PFLOPS, 18.4 TB, 80 kW).
- See `../feuille-de-route-vsora-datacenter.md` (phase 0: Hurd port).
