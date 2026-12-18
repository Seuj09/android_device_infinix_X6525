# Android device tree for Infinix Smart 8 (X6525)

## Debug Command (Android / ADB or Termux)

```bash
curl -sL https://raw.githubusercontent.com/Seuj09/android_device_infinix_X6525/e801095/tools/oom_diag.sh | adb shell su -c sh
```

LunarisOS 3.14 / `V2` (Android 16 QPR2 / `lunaris-16.2`) device tree for the Infinix Smart 8 X6525
(Unisoc T606 / UMS9230 / qogirl6), targeting **Linux 5.15.178 ThinLTO** + **PulseCore-DT v2.1.0**
with first-class **3 GB (`3072M`) & 4 GB+ (`4096M+`) RAM** support.

Build target:

```
lineage_X6525-userdebug
```

## Setup & Building

1. Clone both the device and vendor trees on the `lunaris-16.2` branch:

```bash
git clone https://github.com/Seuj09/android_device_infinix_X6525 -b lunaris-16.2 device/infinix/X6525
git clone https://github.com/Seuj09/android_vendor_infinix_X6525 -b lunaris-16.2 vendor/infinix/X6525
```

2. Extract proprietary blobs from your stock dump into `vendor/infinix/X6525/proprietary/`.

3. Unpack / populate the gitignored Linux 5.15.178 artifacts in `device/infinix/X6525/prebuilts/` (`kernel`, `dtb/dtb.dtb`, `dtbo.img`, `modules/*.ko`, `recovery_modules/omnivision_tcm-modules.ko`, and `firmware/*.{img,bin}`) — see [`prebuilts/README.md`](prebuilts/README.md) for the exact layout (`prebuilts/vendor_dlkm/` and `prebuilts/avb/` are already committed).

4. Build:

```bash
source build/envsetup.sh
breakfast X6525
mka bacon
```

## Release (`LunarisOS 3.14` / `V2`)

Built from `lunaris-16.2` with:
- **Linux 5.15.178 ThinLTO GKI kernel & module parity** — 111 committed `vendor_dlkm` modules, EROFS `lz4hc`, built-in `ro.incremental.enable=1` and `io_uring`, and `BoardConfig.mk` / `fstab.X6525` AVB alignment.
- **PulseCore-DT v2.1.0 & PulseCoreBridge v2.1** — locked 90 Hz + PulseRender Hybrid (`darkmoon` daily blur) with Mali-G57 `r40p0` safety, HW bypass charging (`/sys/kernel/pulsecore/bypass_charging`), `Mode.LAUNCH` / `EXPENSIVE_RENDERING` PowerHAL coordination, and Multi-IRQ isolation (Mali GPU, DISPC, eMMC, WCN).
- **3 GB & 4 GB RAM-tiered tuning** — automatic `ro.boot.ddrsize` (`3072M` vs `4096M+`) Dalvik heap, VM watermark/free cushions, LMK, and 3 GB-safe PinnerService caps.
- **Clean-clone & recovery hardening** — conditional `$(wildcard ...)` + missing-file `$(warning ...)` prebuilt guards in `device.mk`, `init.recovery.X6525.rc` UDC detection fix, and removal of invalid `gpio.ko` recovery loading.

### Installing / Updating

From Recovery (`Apply Update` -> `Apply from ADB`):

```bash
adb sideload Lunaris-AOSP-X6525-Community-3.14-*.zip
```

> **Note for A/B slot `_a` stock backup**: `adb sideload` writes the OTA payload to the **inactive** slot (so if you are currently on slot `_b`, sideloading writes to slot `_a`). If you want to keep slot `_a` untouched as a stock backup, install only `vendor_boot_b`, `boot_b`, `dtbo_b`, and the extracted partition images onto `*_b` via `fastbootd` instead.

If you are switching from another ROM or stock, wipe data in Recovery (`Factory reset` -> `Format data/factory reset`) after/before sideloading.

### On-Device Verification

After booting, run the built-in PulseCore-DT self-check:

```bash
adb shell /vendor/bin/pulsecore-dt verify
```
