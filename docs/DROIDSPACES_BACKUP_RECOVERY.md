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

- **Verify byte alignment & find a valid backup superblock BEFORE wiping `/data`** (always pass `-B 4096` explicitly with `-b` so `e2fsck` uses 4 KB blocks):
  ```sh
  NAME="new"
  echo "Source bytes : $(stat -c %s "/data/local/Droidspaces/Containers/$NAME/rootfs.img")"
  echo "Backup bytes : $(stat -c %s "/external_sd/droidspaces_backup/$NAME/rootfs.img")"
  for sb in 32768 98304 163840 229376 294912 819200 884736 1605632; do
    echo "--- trying backup superblock $sb ---"
    e2fsck -b "$sb" -B 4096 -n "/external_sd/droidspaces_backup/$NAME/rootfs.img" 2>&1 | head -n 8
  done
  ```
- **Repair & test-mount the backup copy on `/external_sd` BEFORE wiping `/data`** (leaves the original on `/data` untouched while proving your files are intact):
  ```sh
  NAME="new"
  IMG="/external_sd/droidspaces_backup/$NAME/rootfs.img"

  # 1. Rebuild primary superblock from backup 32768, clear corrupt journal (inode 8), fix fs
  e2fsck -b 32768 -B 4096 -fy "$IMG"
  # 2. Recreate a clean ext4 journal (if tune2fs is available) & run final clean check
  tune2fs -j "$IMG" 2>/dev/null || true
  e2fsck -fy "$IMG"

  # 3. Test-mount read-only to confirm your container files are intact!
  mkdir -p /tmp/ds_check
  mount -o ro,loop "$IMG" /tmp/ds_check && ls -la /tmp/ds_check /tmp/ds_check/root /tmp/ds_check/home
  umount /tmp/ds_check
  sync
  ```
  *(If `mount -o ro,loop` shows your normal `/root` and `/home`, the container is bootable as-is! **If `/` only shows `lost+found` with hundreds of entries**, that means Block Group 0 / root inode 2 was damaged so `e2fsck` moved your intact subtrees into `lost+found/#<inode>` with all inner filenames preserved — see **Section 5B** below to extract your data into a fresh container!)*

### Inspecting `lost+found` (if `/` only contains `lost+found`)
```sh
mkdir -p /tmp/ds_check
mount -o ro,loop /external_sd/droidspaces_backup/new/rootfs.img /tmp/ds_check

# Show the biggest recovered directories in KB (toybox-compatible sort -rn)
du -sk /tmp/ds_check/lost+found/* 2>/dev/null | sort -rn | head -n 25

# Locate personal dirs/files (home/root dotfiles, git repos, videos, agy)
find /tmp/ds_check/lost+found -maxdepth 3 \
  \( -name '.bashrc' -o -name '.profile' -o -name '.ssh' -o -name '.git' -o -name '*.mp4' -o -name '*.mkv' -o -name '*agy*' \) \
  2>/dev/null | head -n 40

umount /tmp/ds_check
```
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
   - **If you see `E:Error deleting crypt block device ... Unable to format to remove encryption`:** something still holds `/data` (`dm-9`) open. Fix with either:
     - **In OrangeFox (no PC):** Tap **Reboot → Recovery** → if asked for PIN/password, tap **Cancel** (keeps `dm-9` unmounted) → immediately run **Wipe → Format Data → `yes`**.
     - **Or via Fastboot (fastest, 100% clean FBE reset):** Tap **Reboot → Bootloader** (`adb reboot bootloader`), then run on PC:
       ```sh
       fastboot erase userdata
       fastboot erase metadata
       fastboot reboot
       ```
       *(Android `init`/`vold` automatically formats clean F2FS `/data` and `/metadata` on first boot.)*
2. **Reboot → System** and complete Android setup.
3. Restore KernelSU root and reinstall the **Droidspaces** app (do **not** recreate/overwrite your old container name yet).

---

## 5. Step 4 — Restore & Repair the Container `.img`

> **Which section should you follow?**
> - If `mount -o ro,loop` in Step 2 showed your normal `/root`, `/home`, `/etc`, `/usr` → follow **Section 5A** below (direct container restore).
> - If `mount -o ro,loop` only showed `lost+found/` (root inode 2 was lost) → **skip 5A** and jump straight to **Section 5B** below!

### 5A. Direct Full-Container Restore (when `/` tree is intact)

Open a global-namespace root shell (`su -mm`) on Android:

```sh
NAME="new"
SD="$(ls -d /mnt/media_rw/*-* 2>/dev/null | head -n 1)"
[ -z "$SD" ] && SD="$(ls -d /storage/*-* 2>/dev/null | head -n 1)"
echo "Detected SD: $SD"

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
# superblock 32768 first (or whichever sb succeeded above), then run a clean pass:
e2fsck -b 32768 -B 4096 -fy "/data/local/Droidspaces/Containers/$NAME/rootfs.img"
e2fsck -fy "/data/local/Droidspaces/Containers/$NAME/rootfs.img"

# 3. Clear stray immutable flags & restore required Android SELinux context
chattr -R -i "/data/local/Droidspaces/Containers/$NAME" 2>/dev/null || true
chcon u:object_r:vold_data_file:s0 "/data/local/Droidspaces/Containers/$NAME/rootfs.img"
```

Open Droidspaces and start the container — it will load `container.config` and mount the repaired `rootfs.img`.

### 5B. Restoring on Android from `lost+found` into a Fresh Container (when root inode 2 was lost)

If `e2fsck` moved your files into `lost+found/#<inode>` (because Block Group 0 was unreadable), **do not boot the old `rootfs.img` directly as an OS** — its `/` system layout (`/bin`, `/etc`, `/usr`) is scattered by inode. Instead, create a **brand-new clean container** in Droidspaces and pull your intact `/root`, `/home`, `agy` configs, Git repos, and videos straight out of the SD backup.

#### Step 1 — Reinstall Droidspaces & Check Old Container Settings

1. Restore KernelSU Manager (grant root to Termux or ADB shell) and install the **Droidspaces** app.
2. Open a **global-namespace root shell** (`su -mm` in Termux, or `adb shell` → `su -mm`) and auto-detect your SD card's real mount path (on Android 16, loop-mounting from `/storage/XXXX-XXXX` FUSE often fails — **`/mnt/media_rw/XXXX-XXXX`** is the real underlying mount):

```sh
NAME="new"
SD="$(ls -d /mnt/media_rw/*-* 2>/dev/null | head -n 1)"
[ -z "$SD" ] && SD="$(ls -d /storage/*-* 2>/dev/null | head -n 1)"
echo "Detected SD: $SD"
echo "=== OLD container.config ==="
cat "$SD/droidspaces_backup/$NAME/container.config"
```

3. In the **Droidspaces** app, create a **fresh container** (e.g., named `new`, matching the distro/arch from `container.config` above — consider 12–16 GB if you edit video). Start it once so it initializes cleanly, then **Stop** it in Droidspaces before Step 3.

#### Step 2 — Mount the SD Backup Read-Only & Map Which `#INODE` Is Which Folder

> **Important:** Don't blindly copy sample `#INODE` numbers without inspecting them first — for example, a folder with `.bashrc` and `.profile` can just be `/etc/skel`, while your real `/root`, `/home`, `.gemini` (`agy`), repos, and video projects live under other `#INODE` numbers inside `lost+found/`.

In the same `su -mm` root shell, run this deep scan to preview the top 30 largest folders and locate every real user directory at any depth:

```sh
NAME="new"
SD="$(ls -d /mnt/media_rw/*-* 2>/dev/null | head -n 1)"
[ -z "$SD" ] && SD="$(ls -d /storage/*-* 2>/dev/null | head -n 1)"

mkdir -p /data/local/tmp/old_ds
mount | grep -q '/data/local/tmp/old_ds' || \
  mount -t ext4 -o ro,loop "$SD/droidspaces_backup/$NAME/rootfs.img" /data/local/tmp/old_ds

echo "=== 1. TOP 30 LARGEST DIRS (MB) + CONTENTS PREVIEW ==="
du -sk /data/local/tmp/old_ds/lost+found/* 2>/dev/null | sort -rn | head -n 30 | while read kb path; do
  mb=$((kb / 1024))
  preview="$(ls -A "$path" 2>/dev/null | head -n 6 | tr '\n' ' ')"
  echo "${mb}MB  $path  -->  $preview"
done

echo "=== 2. ALL GIT REPOS (ANY DEPTH -> REMOTE URL) ==="
find /data/local/tmp/old_ds/lost+found -type d -name '.git' 2>/dev/null | while read g; do
  url="$(grep 'url =' "$g/config" 2>/dev/null | head -n 1)"
  echo "$g : $url"
done

echo "=== 3. REAL HOME / HISTORY / GEMINI / SSH / VIDEOS (ANY DEPTH) ==="
find /data/local/tmp/old_ds/lost+found \
  \( -name '.bash_history' -o -name '.zsh_history' -o -name '.gemini' -o -name 'workspaces' \
     -o -name 'id_rsa' -o -name 'id_ed25519' -o -name '*.mp4' -o -name '*.mkv' -o -name '*.mov' -o -name '*.webm' \) \
  2>/dev/null | head -n 50

echo "=== 4. PROJECT / REMOTION / AGY BRAINS / STANDALONE FILES (>1MB) ==="
find /data/local/tmp/old_ds/lost+found -maxdepth 3 \( -name 'remotion*' -o -name '.system_generated' -o -name '*.tsx' \) 2>/dev/null | head -n 40
for f in /data/local/tmp/old_ds/lost+found/#*; do
  [ -f "$f" ] || continue
  sz=$(stat -c %s "$f" 2>/dev/null || echo 0)
  if [ "$sz" -gt 1048576 ]; then
    hdr="$(dd if="$f" bs=16 count=1 2>/dev/null | tr -cd '\40-\176')"
    echo "$((sz / 1048576))MB FILE  $f  header=[$hdr]"
  fi
done
```

> **Reading the header preview of standalone files:**
> - `ftyp` / `moov` → **MP4 / MOV video file**
> - `ELF` → Linux executable/shared library (can skip — reinstall via `apt`/`npm`)
> - `SQLite format 3` → database (e.g., `agy` / VS Code state)
> - `PK` → `.zip` archive

#### Step 3 — Copy & Rename Your Verified Folders into Your Fresh Container (Preserves Linux Permissions & `.git`)

Make sure your fresh Droidspaces container is **Stopped**, then mount its `rootfs.img` and copy each identified `#INODE` **with its real human-readable folder name** (not raw `#INODE` names!) straight into `/root/restored/` inside the new container (ext4 → ext4 preserves Linux permissions, executables, symlinks, and `.git` metadata):

```sh
NAME="new"
mkdir -p /data/local/tmp/new_ds
mount -t ext4 -o loop "/data/local/Droidspaces/Containers/$NAME/rootfs.img" /data/local/tmp/new_ds

# Remove any earlier raw #INODE copies if present, then restore with clean names
rm -rf /data/local/tmp/new_ds/root/recovered
DEST="/data/local/tmp/new_ds/root/restored"
mkdir -p "$DEST" "$DEST/agy_brains"

# Example mapping verified via Step 2 (adjust inode -> name to match your scan output)
cp -a '/data/local/tmp/old_ds/lost+found/#376974' "$DEST/PulseCore"
cp -a '/data/local/tmp/old_ds/lost+found/#377139' "$DEST/android_kernel_ums9230"
cp -a '/data/local/tmp/old_ds/lost+found/#377279' "$DEST/android_device_infinix_X6525"
cp -a '/data/local/tmp/old_ds/lost+found/#377521' "$DEST/android_vendor_infinix_X6525"
cp -a '/data/local/tmp/old_ds/lost+found/#393814' "$DEST/edk2-sprd"
cp -a '/data/local/tmp/old_ds/lost+found/#402551' "$DEST/edk2_m5a"
cp -a '/data/local/tmp/old_ds/lost+found/#386287' "$DEST/edk2-x6525-builds"

# Copy any Antigravity (agy) conversation brain directories
for b in '#376987' '#393617' '#377184'; do
  [ -d "/data/local/tmp/old_ds/lost+found/$b" ] && \
    cp -a "/data/local/tmp/old_ds/lost+found/$b" "$DEST/agy_brains/$b"
done

ls -la "$DEST"

# Clean unmount & restore SELinux label before starting Droidspaces
sync
umount /data/local/tmp/new_ds
umount /data/local/tmp/old_ds
chcon u:object_r:vold_data_file:s0 "/data/local/Droidspaces/Containers/$NAME/rootfs.img"
```

> **Tip:** Once you start the fresh container in Droidspaces, all your repos and builds will be neatly named inside `/root/restored/`! Keep the SD card backup (`droidspaces_backup/new/rootfs.img`) until you've confirmed nothing else is missing.

#### Step 4 — Optional: Locate & Back Up Antigravity (`agy`) Sessions (`.pb`), Configs, Skills & Extra Brains

To check whether your resumable `agy` conversation files (`*.pb`), `mcp_config.json`, `GEMINI.md`, `skills`, `rules`, and extra brain folders (e.g., `#376968`) survived on the SD backup:

```sh
NAME="new"
SD="$(ls -d /mnt/media_rw/*-* 2>/dev/null | head -n 1)"
[ -z "$SD" ] && SD="$(ls -d /storage/*-* 2>/dev/null | head -n 1)"

mkdir -p /data/local/tmp/old_ds
mount | grep -q '/data/local/tmp/old_ds' || \
  mount -t ext4 -o ro,loop "$SD/droidspaces_backup/$NAME/rootfs.img" /data/local/tmp/old_ds

echo "=== AGY SESSIONS (.pb), CONFIGS, SKILLS & RULES ==="
find /data/local/tmp/old_ds/lost+found \
  \( -name '*.pb' -o -name 'mcp_config.json' -o -name 'GEMINI.md' \
     -o -name 'conversations' -o -name 'knowledge' -o -name 'antigravity-cli' \
     -o -name 'skills' -o -name 'rules' \) 2>/dev/null \
  | grep -vE '/#(212993|386337)(/|$)' | head -n 60
```

Then (with container `new` **Stopped** in Droidspaces), back up all found `agy` files and any remaining brain dirs into `/root/restored/agy_session_backup/` inside the new container:

```sh
NAME="new"
mkdir -p /data/local/tmp/new_ds
mount -t ext4 -o loop "/data/local/Droidspaces/Containers/$NAME/rootfs.img" /data/local/tmp/new_ds

OUT="/data/local/tmp/new_ds/root/restored/agy_session_backup"
mkdir -p "$OUT/pb" "$OUT/configs" "$OUT/extra_brains"

# Copy any remaining brain folder (e.g. #376968)
for b in '#376968'; do
  [ -d "/data/local/tmp/old_ds/lost+found/$b" ] && \
    cp -a "/data/local/tmp/old_ds/lost+found/$b" "$OUT/extra_brains/$b"
done

# Copy any recovered .pb conversation state files
find /data/local/tmp/old_ds/lost+found -type f -name '*.pb' 2>/dev/null \
  | grep -vE '/#(212993|386337)(/|$)' | while read p; do
    cp -a "$p" "$OUT/pb/"
done

# Copy any recovered mcp_config.json, GEMINI.md, conversations, knowledge, skills, rules
find /data/local/tmp/old_ds/lost+found \
  \( -name 'mcp_config.json' -o -name 'GEMINI.md' -o -name 'conversations' -o -name 'knowledge' -o -name 'skills' -o -name 'rules' \) \
  2>/dev/null | grep -vE '/#(212993|386337)(/|$)' | while read item; do
    base="$(basename "$item")"
    parent="$(basename "$(dirname "$item")")"
    cp -a "$item" "$OUT/configs/${parent}_${base}"
done

ls -la "$OUT" "$OUT/pb" "$OUT/configs" "$OUT/extra_brains"

sync
umount /data/local/tmp/new_ds
umount /data/local/tmp/old_ds
chcon u:object_r:vold_data_file:s0 "/data/local/Droidspaces/Containers/$NAME/rootfs.img"
```

---

## 6. Preventing Future `.img` / `/data` Corruption on X6525

- **Keep free headroom on `/data` AND inside `rootfs.img`:** Heavy video rendering/transcoding can rapidly fill an 8 GB `rootfs.img` or host `/data` (`ENOSPC` → container I/O errors). Keep at least **15–20% free space** inside the container and write large temporary render files to a bind-mounted external SD folder.
- **Dynamic Fsync (`dyn_fsync`) caution during heavy container writes:** On kernels with `fs/dyn_sync_cntrl.c` (`dyn_fsync_active=1`), `fsync()` calls are deferred while the screen is on. Before long heavy write workloads inside a loop-mounted `.img` (such as video encoding), temporarily enforce synchronous flushes:
  ```sh
  echo 0 > /sys/kernel/dyn_fsync/Dyn_fsync_active
  ```
  and re-enable (`1`) afterward if desired.
- **Periodic Snapshots:** Use Droidspaces' built-in Backup button (exports to `/data/local/Droidspaces/Backups/`) before heavy workloads.
