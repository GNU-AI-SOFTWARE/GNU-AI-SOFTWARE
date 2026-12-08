<!--
SPDX-License-Identifier: GPL-3.0-or-later
SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
-->

# Documents Vsora (Jotunn8 / AD1028)

Emplacement réservé pour la **datasheet Jotunn8** et toute documentation
technique reçue de VSORA (Meudon-la-Forêt).

## État

- Demande effectuée auprès de VSORA (formulaire « Download Datasheet » de
  https://vsora.com/jotunn8/ , ou contact direct press@vsora.com).
- **En attente de réception.** Dès réception, déposer ici :
  - `jotunn8-datasheet.pdf` — datasheet officielle Jotunn8 ;
  - éventuellement `sdk-doc/` — documentation SDK/toolchain (généralement
    sous NDA, à ne **pas** publier si la licence l'interdit).

## Provenance à remplir à la réception

| Champ | Valeur |
|---|---|
| Source (URL ou contact) | en attente |
| Date de réception | en attente |
| Licence / conditions de redistribution | à vérifier avant tout commit du PDF |
| Version du document | en attente |

> Règle : ne commiter le PDF que si sa licence autorise la redistribution
> publique (dépôt GPLv3+). Sinon, garder le PDF hors dépôt et ne commiter
> ici que cette fiche de provenance + le lien public.

## Références publiques déjà connues

- Page produit : https://vsora.com/jotunn8/ (datasheet derrière formulaire)
- Chiffres relayés par la presse : 3 200 TFLOPS fp8, 288 Go HBM3e
  (~8 To/s), 5 nm TSMC, packaging 2.5D (8 chiplets calcul + 8 chiplets
  HBM3e), PCIe Gen5 ; serveur Ymir 4U (8x Jotunn8, 25,6 PFLOPS, 2,3 To,
  9 kW) ; rack Gustav (205 PFLOPS, 18,4 To, 80 kW).
- Voir `../feuille-de-route-vsora-datacenter.md` (phase 0 : portage Hurd).
