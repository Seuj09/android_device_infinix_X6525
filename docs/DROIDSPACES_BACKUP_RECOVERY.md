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

> **Important OrangeFox `tar` Gotcha:** OrangeFox recovery's `tar -S` can fail with `tar: short read` on >4 GB sparse `rootfs.img` files. When `/external_sd` is `fuseblk` (exFAT/NTFS) with enough free space for the full apparent size (e.g., 8 GB), use **direct `dd` copy** (Option A). Only split with `split -b 3500m` if your SD card is FAT32 (`vfat`, 4 GB file limit).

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

Replace `<name>` with your container folder name (e.g., `new`).

### Option A (Recommended) — SD Card is `fuseblk` (exFAT/NTFS), `ext4`, or `f2fs`
```sh
mkdir -p /external_sd/droidspaces_backup/<name>
cp -v /data/local/Droidspaces/Containers/<name>/container.config /external_sd/droidspaces_backup/<name>/
dd if=/data/local/Droidspaces/Containers/<name>/rootfs.img of=/external_sd/droidspaces_backup/<name>/rootfs.img bs=4M
sync
ls -lh /external_sd/droidspaces_backup/<name>/
```

> **If `dd` stops with `I/O error`** (damaged sector inside `rootfs.img`), rescue all healthy blocks with `conv=noerror,sync` (replaces only unreadable 4 KB sectors with zeroes so `e2fsck` can repair the rest):
> ```sh
> dd if=/data/local/Droidspaces/Containers/<name>/rootfs.img of=/external_sd/droidspaces_backup/<name>/rootfs.img bs=4k conv=noerror,sync
> sync
> ```

### Option B — SD Card is `vfat` (FAT32 — 4 GB max file size)
```sh
mkdir -p /external_sd/droidspaces_backup/<name>
cp -v /data/local/Droidspaces/Containers/<name>/container.config /external_sd/droidspaces_backup/<name>/
split -b 3500m /data/local/Droidspaces/Containers/<name>/rootfs.img /external_sd/droidspaces_backup/<name>/rootfs.img.part_
sync
ls -lh /external_sd/droidspaces_backup/<name>/
```

### Verify Before Wiping
Confirm the backup size matches the source `rootfs.img` size (`ls -lh /external_sd/droidspaces_backup/<name>/`) and check `dmesg | tail -n 20` for any read errors.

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
# 1. Restore container.config & rootfs.img into /data/local/Droidspaces/Containers/<name>/
mkdir -p /data/local/Droidspaces/Containers/<name>
cp -v /storage/XXXX-XXXX/droidspaces_backup/<name>/container.config /data/local/Droidspaces/Containers/<name>/

# Option A (single rootfs.img):
dd if=/storage/XXXX-XXXX/droidspaces_backup/<name>/rootfs.img of=/data/local/Droidspaces/Containers/<name>/rootfs.img bs=4M
# Option B (split FAT32 parts):
cat /storage/XXXX-XXXX/droidspaces_backup/<name>/rootfs.img.part_* > /data/local/Droidspaces/Containers/<name>/rootfs.img

# Reclaim sparse zero blocks on /data F2FS (shrinks 8G -> ~4.8G actual disk usage)
fallocate -d /data/local/Droidspaces/Containers/<name>/rootfs.img 2>/dev/null || true

# 2. Repair ext4 filesystem corruption inside rootfs.img (fixes "failed to mount .img")
e2fsck -fy /data/local/Droidspaces/Containers/<name>/rootfs.img

# 3. Clear stray immutable flags & restore required Android SELinux context
chattr -R -i /data/local/Droidspaces/Containers/<name> 2>/dev/null || true
chcon u:object_r:vold_data_file:s0 /data/local/Droidspaces/Containers/<name>/rootfs.img
```

Open Droidspaces and start the container — it will load `container.config` and mount the repaired `rootfs.img`.

---

## 6. Preventing Future `.img` / `/data` Corruption on X6525

- **Keep free headroom on `/data`:** Heavy video rendering/transcoding inside a container can rapidly fill both the sparse `.img` and the host F2FS `/data` partition (`ENOSPC` → container I/O errors → host Android app crashes). Keep at least **15–20% free space** on `/data` and write large temporary render files to external SD or clean up temp artifacts regularly.
- **Dynamic Fsync (`dyn_fsync`) caution during heavy container writes:** On kernels with `fs/dyn_sync_cntrl.c` (`dyn_fsync_active=1`), `fsync()` calls are deferred while the screen is on. Before long heavy write workloads inside a loop-mounted `.img` (such as video encoding), you can temporarily enforce synchronous flushes:
  ```sh
  echo 0 > /sys/kernel/dyn_fsync/Dyn_fsync_active
  ```
  and re-enable (`1`) afterward if desired.
- **Periodic Snapshots:** Use Droidspaces' built-in Backup button (exports to `/data/local/Droidspaces/Backups/`) before heavy workloads.
