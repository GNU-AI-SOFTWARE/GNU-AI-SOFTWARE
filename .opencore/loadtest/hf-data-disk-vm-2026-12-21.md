# hf-data.img disk in the VM + /db — 2026-12-21

## Hardware
- `hf-data.img` (8 GiB, raw) attached to the QEMU VM as secondary IDE (`HURD_VM_DATA`
  in `hurd_vm.py`, added option; `if=ide,index=2` — virtio and index=1 block
  the Hurd boot).
- In the VM: disk detected as `/dev/wd1`, formatted ext2 (`mke2fs -t ext2`),
  mounted on `/data` via `settrans -a /data /hurd/ext2fs /dev/wd1`.
- **df: 8.0 GiB, 319 MiB used, 7.3 GiB free.**

## Data
- `training.jsonl.gz` (247 008 833 bytes) transferred to `/data/db/hf/`,
  **`gzip -t` OK** (977 864 HF records, identical to the host).
- `/root/db` → symbolic link to `/data/db`; **`/db` → `/data/db`**:
  the workspace store now lives on hf-data.img.

## Note
- The db-translator (`/db` node → PostgreSQL) could not be remounted: the fresh CI copy
  has no PostgreSQL and the apt postinst hangs on Hurd. The /db content
  (workspace + HF data) is nevertheless on the disk.
