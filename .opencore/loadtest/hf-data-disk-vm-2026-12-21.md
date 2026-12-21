# Disque hf-data.img dans la VM + /db — 2026-12-21

## Matériel
- `hf-data.img` (8 Go, raw) attaché à la VM QEMU en IDE secondaire (`HURD_VM_DATA`
  dans `hurd_vm.py`, option ajoutée ; `if=ide,index=2` — virtio et index=1 bloquent
  le boot Hurd).
- Dans la VM : disque détecté comme `/dev/wd1`, formaté ext2 (`mke2fs -t ext2`),
  monté sur `/data` via `settrans -a /data /hurd/ext2fs /dev/wd1`.
- **df : 8,0 Go, 319 Mo utilisés, 7,3 Go libres.**

## Données
- `training.jsonl.gz` (247 008 833 octets) transféré sur `/data/db/hf/`,
  **`gzip -t` OK** (977 864 enregistrements HF, identique à l'hôte).
- `/root/db` → lien symbolique vers `/data/db` ; **`/db` → `/data/db`** :
  la base du workspace vit maintenant sur hf-data.img.

## Note
- Le db-translator (nœud `/db` → PostgreSQL) n'a pas pu être remonté : la copie CI
  fraîche n'a pas PostgreSQL et le postinst apt bloque sur Hurd. Le contenu /db
  (workspace + données HF) est néanmoins bien sur le disque.
