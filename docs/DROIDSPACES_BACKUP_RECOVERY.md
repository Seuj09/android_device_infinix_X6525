# Droidspaces Backup, Recovery & `.img` Repair Guide (Infinix Smart 8 / X6525)

Step-by-step recovery guide for backing up **Droidspaces** containers from **OrangeFox Recovery** to an external SD card, formatting `/data`, restoring containers cleanly, and repairing corrupted sparse ext4 `.img` files after I/O errors or bootloops.

---

## 1. Official Droidspaces Storage Paths

> Note the capital letters (`Droidspaces`, `Containers`, `Backups`).

| Purpose | Path on Android |
| --- | --- |
| Base directory | `/data/local/Droidspaces/` |
| Container configs & `.img` rootfs | `/data/local/Droidspaces/Containers/<name>/` (`container.config` + `rootfs.img`) |
| App snapshots / backups | `/data/local/Droidspaces/Backups/` |
| Rootfs templates | `/data/local/Droidspaces/rootfs/` |

> **Sparse `.img` Gotcha:** Droidspaces `.img` containers are **sparse ext4 files** (e.g., apparent logical size 20 GB, actual disk usage 3–6 GB). Using plain `cp` to an SD card expands every empty zero block to the full logical size and fails at 4 GB on FAT32 (`vfat`). Always archive with **sparse-aware `tar`** (or split into 3.5 GB parts on FAT32).

---

## 2. Step 1 — Inspect Storage & SD Card in OrangeFox Terminal

Open **OrangeFox → Terminal** (or `adb shell` from a PC while in OrangeFox):

```sh
# Check SD card mount point, filesystem type (vfat vs exfat/ext4), and free space
mount | grep -iE 'sdcard|external_sd|mmcblk1'
df -h | grep -iE 'data|sdcard|external_sd|mmcblk1'

# Check Droidspaces apparent vs actual sparse disk usage
ls -lh /data/local/Droidspaces/Containers/*/* 2>/dev/null
du -sh /data/local/Droidspaces/Containers/* 2>/dev/null

# Optional: inspect recovery dmesg for F2FS / eMMC / ENOSPC errors
dmesg | grep -iE 'f2fs|mmc|i/o error|enospc|corrupt|read-only|remount' | tail -n 40
```

Replace `/external_sd` in the commands below with your actual SD card mount path if different.

> **X6525 OrangeFox notes (verified on device):**
> - Decrypted `/data` mounts on `/dev/block/dm-9` (`f2fs`). Seeing `F2FS-fs (mmcblk0p73): Magic Mismatch` in recovery `dmesg` is **normal** — raw `userdata` is encrypted behind `dm-9` (`dm-default-key`). Look for `F2FS-fs (dm-9): Mounted with checkpoint version = ...` to confirm `/data` is healthy.
> - External SD card (`/dev/block/mmcblk1`) mounts at `/external_sd`. If `mount` shows `type fuseblk` (exFAT/NTFS), there is **no 4 GB file limit** (use Option A below). If `type vfat` (FAT32), use Option B.

---

## 3. Step 2 — Back Up `/data/local/Droidspaces` to SD Card

### Option A — SD Card is `exfat`, `ext4`, or `f2fs` (no 4 GB file limit)
```sh
mkdir -p /external_sd/droidspaces_backup
tar -Sczf /external_sd/droidspaces_backup/Droidspaces.tar.gz -C /data/local Droidspaces
sync
ls -lh /external_sd/droidspaces_backup/Droidspaces.tar.gz
```

### Option B — SD Card is `vfat` (FAT32 — 4 GB max file size)
```sh
mkdir -p /external_sd/droidspaces_backup
tar -Sczf - -C /data/local Droidspaces | split -b 3500m - /external_sd/droidspaces_backup/Droidspaces.tar.gz.part_
sync
ls -lh /external_sd/droidspaces_backup/
```

> **Busybox fallback:** If OrangeFox's `tar` does not recognize `-S`, drop `-S` and use `-czf` instead (`gzip` still compresses empty sparse zero blocks down to almost nothing).

### Verify the Archive Before Wiping
```sh
# Option A:
tar -tzf /external_sd/droidspaces_backup/Droidspaces.tar.gz | head -n 30

# Option B:
cat /external_sd/droidspaces_backup/Droidspaces.tar.gz.part_* | tar -tzf - | head -n 30
```

Also copy anything else you want to keep from `/data/media/0/` (`DCIM`, `Downloads`, `Documents`, etc.) onto `/external_sd` before formatting.

---

## 4. Step 3 — Optional Pre-Wipe Triage OR Format Data

If `/data` (`dm-9`) mounted cleanly with plenty of free space and zero `mmcblk0` I/O errors, the bootloop may just be corrupted ART/Dalvik cache or a broken KernelSU module state from the crash. **After verifying your backup above**, you can optionally try booting once without wiping:

```sh
for m in /data/adb/modules/*; do [ -d "$m" ] && touch "$m/disable"; done
rm -rf /data/dalvik-cache/*
```

Reboot to System to test. If apps still crash or you prefer a completely clean slate:

1. In OrangeFox: **Wipe → Format Data → type `yes`**.
2. **Reboot → System** and complete Android setup.
3. Restore KernelSU root and reinstall the **Droidspaces** app (do **not** recreate/overwrite your old container name yet).

---

## 5. Step 4 — Restore & Repair the Container `.img`

Open a root shell (`su`) on Android (find your SD card path with `ls /storage/` and replace `XXXX-XXXX` below):

```sh
# 1. Restore /data/local/Droidspaces (use -S if GNU/toybox tar supports sparse restore)
# Option A (single archive):
tar -Sxzf /storage/XXXX-XXXX/droidspaces_backup/Droidspaces.tar.gz -C /data/local
# Option B (split FAT32 archive):
cat /storage/XXXX-XXXX/droidspaces_backup/Droidspaces.tar.gz.part_* | tar -Sxzf - -C /data/local
# (If tar rejects -S, re-run with -xzf instead.)

# 2. Repair ext4 filesystem corruption inside rootfs.img (fixes "failed to mount .img")
e2fsck -fy /data/local/Droidspaces/Containers/<container_name>/rootfs.img

# 3. Clear stray immutable flags & restore required Android SELinux context
chattr -R -i /data/local/Droidspaces/Containers/<container_name> 2>/dev/null || true
chcon u:object_r:vold_data_file:s0 /data/local/Droidspaces/Containers/<container_name>/rootfs.img
```

Open Droidspaces and start the container — it will load `container.config` and mount the repaired `rootfs.img`.

> **Tip:** If you extracted without `-S` and want to reclaim sparse zero blocks inside `/data` afterward, run `fallocate -d /data/local/Droidspaces/Containers/<container_name>/rootfs.img` (when the container is stopped).

---

## 6. Preventing Future `.img` / `/data` Corruption on X6525

- **Keep free headroom on `/data`:** Heavy video rendering/transcoding inside a container can rapidly fill both the sparse `.img` and the host F2FS `/data` partition (`ENOSPC` → container I/O errors → host Android app crashes). Keep at least **15–20% free space** on `/data` and write large temporary render files to external SD or clean up temp artifacts regularly.
- **Dynamic Fsync (`dyn_fsync`) caution during heavy container writes:** On kernels with `fs/dyn_sync_cntrl.c` (`dyn_fsync_active=1`), `fsync()` calls are deferred while the screen is on. Before long heavy write workloads inside a loop-mounted `.img` (such as video encoding), you can temporarily enforce synchronous flushes:
  ```sh
  echo 0 > /sys/kernel/dyn_fsync/Dyn_fsync_active
  ```
  and re-enable (`1`) afterward if desired.
- **Periodic Snapshots:** Use Droidspaces' built-in Backup button (exports to `/data/local/Droidspaces/Backups/`) before heavy workloads.
