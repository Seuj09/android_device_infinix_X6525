# prebuilts

Directory layout for the Linux 5.15.178 ThinLTO GKI kernel, modules, firmware,
and AVB artifacts used by `BoardConfig.mk` and `device.mk`:

```
prebuilts/
  kernel                                     # [gitignored] Linux 5.15.178 Image (from boot.img or out-of-tree kernel build)
  dtb/dtb.dtb                                # [gitignored] 1-entry mkdtboimg DT table (dtb-vendor_boot.img, magic 0xd7b7ab1e; NEVER raw ums9230-base.dtb)
  dtbo.img                                   # [gitignored] ums9230-x6525-overlay DTBO partition image
  modules/*.ko                               # [gitignored] First-stage vendor_ramdisk & recovery modules (92 modules matching rootdir/etc/modules.load*)
  recovery_modules/omnivision_tcm-modules.ko # [gitignored] Recovery touch driver (optional/guarded in device.mk; gpio.ko is intentionally omitted)
  firmware/                                  # [gitignored] Touch/panel firmware blobs (optional/guarded in device.mk)
    hdl_firmware_00.img
    hdl_firmware_01.img
    focaltech_ts_fw.bin
    novatek_ts_fw.bin
  vendor_dlkm/                               # [committed] 111 Linux 5.15.178 vendor_dlkm *.ko modules + depmod/insmod metadata
  avb/                                       # [committed] GSI AVB public keys (q/r/s-gsi.avbpubkey) + Android.bp
```

## How the build consumes them

`BoardConfig.mk` consumes the kernel image, DTB, DTBO, and first-stage modules:

```make
TARGET_PREBUILT_KERNEL := $(DEVICE_PATH)/prebuilts/kernel
BOARD_PREBUILT_DTBIMAGE_DIR := $(DEVICE_PATH)/prebuilts/dtb
BOARD_PREBUILT_DTBOIMAGE := $(DEVICE_PATH)/prebuilts/dtbo.img
BOARD_VENDOR_RAMDISK_KERNEL_MODULES := $(wildcard $(DEVICE_PATH)/prebuilts/modules/*.ko)
```

`BOARD_PREBUILT_DTBIMAGE_DIR` must contain a single `*.dtb` file named `dtb.dtb`.
**CRITICAL (Unisoc LK DTB magic):** `prebuilts/dtb/dtb.dtb` **MUST** be the
1-entry `mkdtboimg` DT table (`dtb-vendor_boot.img`, magic `0xd7b7ab1e`,
`id=0`, `rev=0`, `page_size=2048`) — **never** the raw flattened device tree
`ums9230-base.dtb` (magic `0xd00dfeed`). Flashing a raw `0xd00dfeed` blob in
`vendor_boot`'s DTB section causes an immediate Unisoc LK DTB load failure
(no-boot). Copy `dtb-vendor_boot.img` as the sole file `prebuilts/dtb/dtb.dtb`.

`device.mk` consumes:
- `prebuilts/vendor_dlkm/*` (committed) — installed to `/vendor_dlkm/lib/modules/` (111 `.ko` modules + `modules.load`, `modules.load.cali`, `modules.load.charger`, `modules.dep`, `modules.alias`, `modules.softdep`, `init.insmod.cfg`).
- `prebuilts/avb/*` (committed) — GSI AVB public keys for `vendor_ramdisk` and `recovery`.
- `prebuilts/recovery_modules/omnivision_tcm-modules.ko` (gitignored) — copied to recovery `/vendor/lib/modules/`; guarded with `$(wildcard ...)` + `$(warning ...)` so clean clones parse cleanly while warning builders if absent.
- `prebuilts/firmware/{hdl_firmware_00.img,hdl_firmware_01.img,focaltech_ts_fw.bin,novatek_ts_fw.bin}` (gitignored) — copied to both `/lib/firmware/` and `/vendor/firmware/` in `vendor_ramdisk` and `recovery`; guarded with `$(wildcard ...)` + `$(warning ...)` if any blob is missing.

## Git hygiene

Large kernel/boot binaries and touch firmware are listed in `.gitignore` so clean
clones stay lightweight. Populate the gitignored paths from your matching Linux
5.15.178 build or unpacked `boot.img` / `vendor_boot.img` / `dtbo.img` before
running `mka bacon` (or `mka vendorbootimage recoveryimage`).
