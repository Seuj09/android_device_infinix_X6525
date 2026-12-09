# Droidspaces Backup, Recovery & `.img` Repair Guide (Infinix Smart 8 / X6525)

Step-by-step recovery guide for backing up **Droidspaces** containers from **OrangeFox Recovery** to an external SD card, diagnosing `I/O error` on `rootfs.img`, formatting `/data`, restoring containers cleanly, and repairing corrupted sparse ext4 `.img` files.

> Every shell block below uses `NAME="new"` (no `<name>` angle brackets) so you can paste safely without shell redirection errors — just change `new` if your container has a different folder name.

---

## 1. Official Droidspaces Storage Paths

> Note the capital letters (`Droidspaces`, `Containers`, `Backups`).

| Purpose | Path on Android |
| --- | --- |
| Base directory | `/data/local/Droidspaces/` |
| Container configs & `.img` rootfs | `/data/local/Droidspaces/Containers/<name>/` (`container.config` + `rootfs.img`) |
| App snapshots / backups | `/data/local/Droidspaces/Backups/` |
| Rootfs templates | `/data/local/Droidspaces/rootfs/` |

> **Important OrangeFox `tar` Gotcha:** OrangeFox recovery's `tar -S` fails with `tar: short read` on >4 GB sparse `rootfs.img` files. Use **direct `dd` copy** on `fuseblk` (exFAT/NTFS) SD cards, or `split -b 3500m` on FAT32 (`vfat`).

---

## 2. Step 1 — Inspect Storage & SD Card in OrangeFox Terminal

Open **OrangeFox → Terminal** (or `adb shell` from a PC while in OrangeFox):

```sh
mount | grep -iE 'sdcard|external_sd|mmcblk1'
df -h | grep -iE 'data|sdcard|external_sd|mmcblk1'
ls -lh /data/local/Droidspaces/Containers/*/* 2>/dev/null
du -sh /data/local/Droidspaces/Containers/* 2>/dev/null
dmesg | grep -iE 'f2fs|mmc|i/o error|enospc|corrupt|read-only|remount' | tail -n 40
```

> **X6525 OrangeFox notes (verified on device):**
> - Decrypted `/data` mounts on `/dev/block/dm-9` (`f2fs`). Seeing `F2FS-fs (mmcblk0p73): Magic Mismatch` in recovery `dmesg` is **normal** — raw `userdata` is encrypted behind `dm-9` (`dm-default-key`). Look for `F2FS-fs (dm-9): Mounted with checkpoint version = ...` to confirm `/data` is healthy.
> - External SD card (`/dev/block/mmcblk1`) mounts at `/external_sd`. If `mount` shows `type fuseblk` (exFAT/NTFS), there is **no 4 GB file limit** (use Option A below). If `type vfat` (FAT32), use Option B.

---

## 3. Step 2 — Back Up `/data/local/Droidspaces` to SD Card

### Option A (Recommended) — SD Card is `fuseblk` (exFAT/NTFS), `ext4`, or `f2fs`
```sh
NAME="new"
mkdir -p "/external_sd/droidspaces_backup/$NAME"
cp -v "/data/local/Droidspaces/Containers/$NAME/container.config" "/external_sd/droidspaces_backup/$NAME/"
dd if="/data/local/Droidspaces/Containers/$NAME/rootfs.img" of="/external_sd/droidspaces_backup/$NAME/rootfs.img" bs=4M
sync
ls -lh "/external_sd/droidspaces_backup/$NAME/"
```

### If `dd` Hits `read error: I/O error` — Probe & Rescue
First check the exact kernel error and probe multiple offsets (0 MB, 10 MB, 100 MB, 1 GB) to see whether only a few sectors are damaged vs the whole file:

```sh
NAME="new"
echo "=== 1. KERNEL ERROR ==="
dmesg | tail -n 30

echo "=== 2. COPY container.config ==="
mkdir -p "/external_sd/droidspaces_backup/$NAME"
cp -v "/data/local/Droidspaces/Containers/$NAME/container.config" "/external_sd/droidspaces_backup/$NAME/"

echo "=== 3. PROBE rootfs.img AT 0MB / 10MB / 100MB / 1GB ==="
for s in 0 2560 25600 262144; do
  dd if="/data/local/Droidspaces/Containers/$NAME/rootfs.img" of=/dev/null bs=4k count=1 skip=$s 2>&1 | tr '\n' ' '
  echo "(skip=$s)"
done
```

- **If some offsets return `1+0 records in`** (e.g., `skip=0` fails while `10 MB`/`100 MB`/`1 GB` succeed): only specific 4 KB pages are damaged — rescue all healthy pages with **exact 4 KB page alignment** (`bs=4k` piped into `bs=4M` for fast SD writes):
  ```sh
  NAME="new"
  dd if="/data/local/Droidspaces/Containers/$NAME/rootfs.img" bs=4k conv=noerror,sync 2>/tmp/dd_err.log \
    | dd of="/external_sd/droidspaces_backup/$NAME/rootfs.img" bs=4M
  sync
  echo "Source bytes : $(stat -c %s "/data/local/Droidspaces/Containers/$NAME/rootfs.img")"
  echo "Backup bytes : $(stat -c %s "/external_sd/droidspaces_backup/$NAME/rootfs.img")"
  echo "Read errors  : $(grep -c 'I/O error' /tmp/dd_err.log)"
  ```
  > **Why `bs=4k` piped to `bs=4M` (NOT `bs=64k` directly)?**
  > With `bs=64k`, a bad 4 KB page mid-chunk causes a short/partial read that `conv=sync` pads to 64 KB, shifting all subsequent blocks out of alignment (breaking ext4 superblock/inode offsets). Reading at exact `PAGE_SIZE` (`bs=4k`) produces **zero partial reads** and an **exact byte-for-byte aligned** image, while piping into `dd bs=4M` keeps SD card writes fast (~6–8 min) and avoids terminal spam.

- **Verify byte alignment & find a valid backup superblock BEFORE wiping `/data`** (read-only check across all standard 4 KB-block ext4 backup superblocks):
  ```sh
  NAME="new"
  echo "Source bytes : $(stat -c %s "/data/local/Droidspaces/Containers/$NAME/rootfs.img")"
  echo "Backup bytes : $(stat -c %s "/external_sd/droidspaces_backup/$NAME/rootfs.img")"
  for sb in 32768 98304 163840 229376 294912 819200 884736 1605632; do
    echo "--- trying backup superblock $sb ---"
    e2fsck -b "$sb" -n "/external_sd/droidspaces_backup/$NAME/rootfs.img" 2>&1 | head -n 8
  done
  ```
  *(First confirm `Backup bytes` == `Source bytes` (`8589934592`). If `32768` says `Bad magic number`, one of the other backup superblocks — e.g., `98304`, `163840`, `229376`, `294912`, `819200`, `884736`, or `1605632` — will report the ext4 filesystem and begin Pass 1! Note whichever `sb` succeeds and use `-b <sb>` in Step 4.)*
- **If ALL offsets return `I/O error`**: check the `dmesg` output above — it indicates either an F2FS inline-crypto/key mismatch in recovery or severe F2FS/eMMC block damage.

### Option B — SD Card is `vfat` (FAT32 — 4 GB max file size)
```sh
NAME="new"
mkdir -p "/external_sd/droidspaces_backup/$NAME"
cp -v "/data/local/Droidspaces/Containers/$NAME/container.config" "/external_sd/droidspaces_backup/$NAME/"
split -b 3500m "/data/local/Droidspaces/Containers/$NAME/rootfs.img" "/external_sd/droidspaces_backup/$NAME/rootfs.img.part_"
sync
ls -lh "/external_sd/droidspaces_backup/$NAME/"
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

Open a root shell (`su`) on Android (find your SD card ID with `ls /storage/` and set `SD` and `NAME` below):

```sh
SD="/storage/XXXX-XXXX"
NAME="new"

# 1. Restore container.config & rootfs.img into /data/local/Droidspaces/Containers/$NAME/
mkdir -p "/data/local/Droidspaces/Containers/$NAME"
cp -v "$SD/droidspaces_backup/$NAME/container.config" "/data/local/Droidspaces/Containers/$NAME/"

# Option A (single rootfs.img):
dd if="$SD/droidspaces_backup/$NAME/rootfs.img" of="/data/local/Droidspaces/Containers/$NAME/rootfs.img" bs=4M
# Option B (split FAT32 parts — use instead of dd above if split):
# cat "$SD/droidspaces_backup/$NAME/rootfs.img.part_"* > "/data/local/Droidspaces/Containers/$NAME/rootfs.img"

# Reclaim sparse zero blocks on /data F2FS (shrinks 8G -> ~4.8G actual disk usage)
fallocate -d "/data/local/Droidspaces/Containers/$NAME/rootfs.img" 2>/dev/null || true

# 2. Repair ext4 filesystem corruption inside rootfs.img (fixes "failed to mount .img")
# If block 0 (primary superblock) had an I/O error during rescue, rebuild it from backup
# superblock 32768 first (if 32768 fails, try -b 98304 or -b 163840), then run a clean pass:
e2fsck -b 32768 -fy "/data/local/Droidspaces/Containers/$NAME/rootfs.img"
e2fsck -fy "/data/local/Droidspaces/Containers/$NAME/rootfs.img"

# 3. Clear stray immutable flags & restore required Android SELinux context
chattr -R -i "/data/local/Droidspaces/Containers/$NAME" 2>/dev/null || true
chcon u:object_r:vold_data_file:s0 "/data/local/Droidspaces/Containers/$NAME/rootfs.img"
```

Open Droidspaces and start the container — it will load `container.config` and mount the repaired `rootfs.img`.

---

## 6. Preventing Future `.img` / `/data` Corruption on X6525

- **Keep free headroom on `/data` AND inside `rootfs.img`:** Heavy video rendering/transcoding can rapidly fill an 8 GB `rootfs.img` or host `/data` (`ENOSPC` → container I/O errors). Keep at least **15–20% free space** inside the container and write large temporary render files to a bind-mounted external SD folder.
- **Dynamic Fsync (`dyn_fsync`) caution during heavy container writes:** On kernels with `fs/dyn_sync_cntrl.c` (`dyn_fsync_active=1`), `fsync()` calls are deferred while the screen is on. Before long heavy write workloads inside a loop-mounted `.img` (such as video encoding), temporarily enforce synchronous flushes:
  ```sh
  echo 0 > /sys/kernel/dyn_fsync/Dyn_fsync_active
  ```
  and re-enable (`1`) afterward if desired.
- **Periodic Snapshots:** Use Droidspaces' built-in Backup button (exports to `/data/local/Droidspaces/Backups/`) before heavy workloads.
