#!/usr/bin/env python3
"""
Post-process a built LunarisOS/Android 16 vendor tree or vendor.img for Infinix X6525 (VNDK v33):
1. Removes Android 16 VNDK libraries from /vendor/lib{,64}/ that shadow
   /apex/com.android.vndk.v33/lib{,64}/ (fixing libapexsupport.so and libbase ABI breaks).
2. Restores stock VNDK v33 binaries and libraries from vendor/infinix/X6525/proprietary/vendor/
   while explicitly protecting Device-Tree-owned files (pulsecore-dt, x6525-*.rc, power_*.xml,
   cgroups.json, task_profiles.json, audio_effects.xml, fstab.*, init.ram.gms.rc).
3. Installs missing stock protobuf-3.9.1, wifi keystore, libcppbor_external, libvpx, and
   wifi@1.0..1.6 HIDL libraries needed by stock VNDK v33 HALs.
4. Replaces Android 16 AIDL wifi/supplicant manifests & rc with stock VNDK v33 wifi@1.0 + supplicant v1.
5. Runs transitive readelf DT_NEEDED closure across all vendor ELFs and verifies zero shadowed
   VNDK v33 libraries and a valid /vendor/lib/modules symlink.
6. Supports two modes:
   - Target-files mode (preferred for CI & OTA zips):
       fix_vendor_vndk33.py --target-files-dir <target_files_dir> [--top <android_top>]
     Mutates <target_files_dir>/VENDOR in-place, updates META/vendor_filesystem_config.txt,
     and removes stale IMAGES/{vendor,vbmeta_vendor,vbmeta,super_empty}.img so
     `add_img_to_target_files -a` rebuilds EROFS lz4hc vendor.img + AVB descriptors cleanly.
   - Standalone vendor.img mode:
       fix_vendor_vndk33.py <in_vendor.img> <out_vendor.img> [android_top]
     Extracts, patches, and repacks vendor.img with mkfs.erofs -zlz4hc.
"""
import argparse
import os
import re
import shutil
import subprocess
import sys
import tempfile


# Device-Tree-owned files under /vendor that must NEVER be overwritten by older V2 blobs.
DT_PROTECTED_FILES = {
    "bin/pulsecore-dt",
    "etc/audio_effects.xml",
    "etc/cgroups.json",
    "etc/fstab.X6525",
    "etc/fstab.enableswap",
    "etc/init/a-x6525-face.rc",
    "etc/init/hw/init.ram.gms.rc",
    "etc/init/x6525-perf.rc",
    "etc/init/x6525-usb.rc",
    "etc/power_resource_file_info.xml",
    "etc/power_scene_config.xml",
    "etc/task_profiles.json",
}

EXTRA_STOCK_LIBS = [
    ("lib", "libprotobuf-cpp-lite-3.9.1.so"),
    ("lib", "libprotobuf-cpp-full-3.9.1.so"),
    ("lib64", "libprotobuf-cpp-lite-3.9.1.so"),
    ("lib64", "libprotobuf-cpp-full-3.9.1.so"),
    ("lib64", "libkeystore-wifi-hidl.so"),
    ("lib64", "libkeystore-engine-wifi-hidl.so"),
    ("lib64", "android.system.wifi.keystore@1.0.so"),
    ("lib64", "libcppbor_external.so"),
    ("lib", "libvpx.so"),
    ("lib64", "android.hardware.wifi@1.0.so"),
    ("lib64", "android.hardware.wifi@1.1.so"),
    ("lib64", "android.hardware.wifi@1.2.so"),
    ("lib64", "android.hardware.wifi@1.3.so"),
    ("lib64", "android.hardware.wifi@1.4.so"),
    ("lib64", "android.hardware.wifi@1.5.so"),
    ("lib64", "android.hardware.wifi@1.6.so"),
]


def default_android_top():
    # tools/fix_vendor_vndk33.py -> device/infinix/X6525 -> <android_top>
    here = os.path.dirname(os.path.abspath(__file__))
    cand = os.path.abspath(os.path.join(here, "..", "..", "..", ".."))
    if os.path.isdir(os.path.join(cand, "vendor/infinix/X6525")):
        return cand
    return os.getcwd()


def load_vndk33_sets(top):
    vndk_root = os.path.join(top, "prebuilts/vndk/v33/arm64")
    vndk64, vndk32 = set(), set()
    for sub in ("vndk-core", "vndk-sp"):
        p64 = os.path.join(vndk_root, "arch-arm64-armv8-a/shared", sub)
        p32 = os.path.join(vndk_root, "arch-arm-armv8-a/shared", sub)
        if os.path.isdir(p64):
            vndk64.update(os.listdir(p64))
        if os.path.isdir(p32):
            vndk32.update(os.listdir(p32))
    # Fallback minimal guard if prebuilts/vndk/v33 is absent
    vndk64.update({"libbase.so", "libapexsupport.so"})
    vndk32.update({"libbase.so", "libapexsupport.so"})
    return vndk64, vndk32


def load_llndk33_set(top):
    llndk33 = set()
    gsi33 = os.path.join(top, "build/make/target/product/gsi/33.txt")
    if os.path.isfile(gsi33):
        with open(gsi33, encoding="utf-8") as f:
            for line in f:
                if line.startswith("LLNDK: "):
                    llndk33.add(line.split()[1].strip())
    return llndk33


def patch_vendor_dir(root, top):
    prop = os.path.join(top, "vendor/infinix/X6525/proprietary/vendor")
    dt_root = os.path.join(top, "device/infinix/X6525")
    if not os.path.isdir(prop):
        sys.exit(f"ERROR: proprietary vendor dir not found: {prop}")

    vndk64, vndk32 = load_vndk33_sets(top)
    llndk33 = load_llndk33_set(top)
    added_files = []

    # 1. Remove A16 VNDK libraries shadowing /apex/com.android.vndk.v33/lib{,64}/
    removed = []
    for arch, vndk in (("lib64", vndk64), ("lib", vndk32)):
        arch_dir = os.path.join(root, arch)
        if not os.path.isdir(arch_dir):
            continue
        for fn in sorted(os.listdir(arch_dir)):
            full = os.path.join(arch_dir, fn)
            if os.path.islink(full) and fn == "modules":
                continue
            if fn in vndk and not os.path.exists(os.path.join(prop, arch, fn)):
                os.unlink(full)
                removed.append(f"{arch}/{fn}")

    # 2. Restore stock VNDK v33 binaries & libraries where Soong installed A16 copies,
    #    never touching DT-owned files.
    restored_bin, restored_lib = 0, 0
    for sub in ("bin", "bin/hw"):
        pdir = os.path.join(prop, sub)
        if not os.path.isdir(pdir):
            continue
        for fn in os.listdir(pdir):
            rel = f"{sub}/{fn}"
            if rel in DT_PROTECTED_FILES:
                continue
            src, dst = os.path.join(pdir, fn), os.path.join(root, sub, fn)
            if (
                os.path.isfile(src)
                and not os.path.islink(src)
                and os.path.isfile(dst)
                and not os.path.islink(dst)
                and os.path.getsize(src) != os.path.getsize(dst)
            ):
                shutil.copy2(src, dst)
                os.chmod(dst, 0o755)
                restored_bin += 1

    for arch in ("lib64", "lib", "lib64/hw", "lib/hw"):
        pdir = os.path.join(prop, arch)
        if not os.path.isdir(pdir):
            continue
        for fn in os.listdir(pdir):
            rel = f"{arch}/{fn}"
            if rel in DT_PROTECTED_FILES:
                continue
            src, dst = os.path.join(pdir, fn), os.path.join(root, arch, fn)
            if (
                os.path.isfile(src)
                and not os.path.islink(src)
                and os.path.isfile(dst)
                and not os.path.islink(dst)
                and os.path.getsize(src) != os.path.getsize(dst)
            ):
                shutil.copy2(src, dst)
                os.chmod(dst, 0o644)
                restored_lib += 1

    # 3. Install missing stock protobuf-3.9.1, wifi keystore, cppbor, libvpx, and wifi@1.0..1.6 HIDL libs
    for arch, fn in EXTRA_STOCK_LIBS:
        src, dst = os.path.join(prop, arch, fn), os.path.join(root, arch, fn)
        if os.path.isfile(src) and not os.path.exists(dst):
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            shutil.copy2(src, dst)
            os.chmod(dst, 0o644)
            added_files.append((f"{arch}/{fn}", 0o644))

    # 4. Replace A16 AIDL wifi HAL + v4 supplicant manifest with stock VNDK v33 HIDL 1.6 + v1 supplicant
    for stale in (
        "bin/hw/android.hardware.wifi-service-lazy",
        "etc/init/android.hardware.wifi-service-lazy.rc",
        "etc/vintf/manifest/android.hardware.wifi-service.xml",
        "etc/vintf/manifest/android.hardware.wifi.xml",
    ):
        p = os.path.join(root, stale)
        if os.path.lexists(p):
            os.unlink(p)

    for rel, mode in (
        ("bin/hw/android.hardware.wifi@1.0-service-lazy", 0o755),
        ("etc/init/android.hardware.wifi@1.0-service-lazy.rc", 0o644),
        ("etc/vintf/manifest/android.hardware.wifi@1.0-service.xml", 0o644),
        ("etc/init/android.hardware.wifi.supplicant-service.rc", 0o644),
        ("etc/vintf/manifest/android.hardware.wifi.supplicant.xml", 0o644),
    ):
        src, dst = os.path.join(prop, rel), os.path.join(root, rel)
        if os.path.isfile(src):
            existed = os.path.lexists(dst)
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            shutil.copy2(src, dst)
            os.chmod(dst, mode)
            if not existed:
                added_files.append((rel, mode))

    # 5. Re-sync DT-owned vendor files so V2 blobs can never shadow current DT commits
    dt_sync_map = [
        ("rootdir/bin/pulsecore-dt", "bin/pulsecore-dt", 0o755),
        ("rootdir/etc/audio_effects.xml", "etc/audio_effects.xml", 0o644),
        ("rootdir/etc/cgroups.json", "etc/cgroups.json", 0o644),
        ("rootdir/etc/fstab.X6525", "etc/fstab.X6525", 0o644),
        ("rootdir/etc/fstab.enableswap", "etc/fstab.enableswap", 0o644),
        ("rootdir/etc/init/a-x6525-face.rc", "etc/init/a-x6525-face.rc", 0o644),
        ("rootdir/etc/init/hw/init.ram.gms.rc", "etc/init/hw/init.ram.gms.rc", 0o644),
        ("rootdir/etc/init/x6525-perf.rc", "etc/init/x6525-perf.rc", 0o644),
        ("rootdir/etc/init/x6525-usb.rc", "etc/init/x6525-usb.rc", 0o644),
        ("rootdir/etc/power_resource_file_info.xml", "etc/power_resource_file_info.xml", 0o644),
        ("rootdir/etc/power_scene_config.xml", "etc/power_scene_config.xml", 0o644),
        ("rootdir/etc/task_profiles.json", "etc/task_profiles.json", 0o644),
    ]
    for dt_rel, v_rel, mode in dt_sync_map:
        src = os.path.join(dt_root, dt_rel)
        dst = os.path.join(root, v_rel)
        if os.path.isfile(src):
            existed = os.path.lexists(dst)
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            shutil.copy2(src, dst)
            os.chmod(dst, mode)
            if not existed:
                added_files.append((v_rel, mode))

    # Ensure executable bits on all vendor/bin{,/hw} binaries
    for sub in ("bin", "bin/hw"):
        sdir = os.path.join(root, sub)
        if not os.path.isdir(sdir):
            continue
        for fn in os.listdir(sdir):
            p = os.path.join(sdir, fn)
            if os.path.isfile(p) and not os.path.islink(p):
                os.chmod(p, 0o755)

    # 6. Transitive ELF dependency closure across all vendor ELFs
    auto_copied = []
    while True:
        avail64 = (
            set(os.listdir(os.path.join(root, "lib64")))
            | set(os.listdir(os.path.join(root, "lib64/hw")))
            | vndk64
            | llndk33
        )
        avail32 = (
            set(os.listdir(os.path.join(root, "lib")))
            | set(os.listdir(os.path.join(root, "lib/hw")))
            | vndk32
            | llndk33
        )
        added_this_round = 0
        for dirpath, _, files in os.walk(root):
            if any(x in dirpath for x in ("/firmware", "/etc", "/app", "/overlay")):
                continue
            for fn in files:
                p = os.path.join(dirpath, fn)
                if os.path.islink(p) or not os.path.isfile(p):
                    continue
                with open(p, "rb") as f:
                    if f.read(4) != b"\x7fELF":
                        continue
                out = subprocess.run(["readelf", "-h", "-d", p], capture_output=True, text=True)
                if out.returncode != 0:
                    continue
                is64 = "ELF64" in out.stdout
                arch = "lib64" if is64 else "lib"
                avail = avail64 if is64 else avail32
                for line in out.stdout.splitlines():
                    if "(NEEDED)" in line and "[" in line:
                        lib = line.split("[")[1].split("]")[0]
                        if lib not in avail:
                            src = os.path.join(prop, arch, lib)
                            dst = os.path.join(root, arch, lib)
                            if os.path.isfile(src) and not os.path.exists(dst):
                                shutil.copy2(src, dst)
                                os.chmod(dst, 0o644)
                                avail.add(lib)
                                auto_copied.append(f"{arch}/{lib}")
                                added_files.append((f"{arch}/{lib}", 0o644))
                                added_this_round += 1
        if added_this_round == 0:
            break

    # 7. Verify /vendor/lib/modules compat symlink and zero shadowed A16 VNDK libs
    mod_link = os.path.join(root, "lib/modules")
    if not os.path.islink(mod_link):
        sys.exit(f"ERROR: /vendor/lib/modules symlink missing in {root}!")

    shadowed = []
    for arch in ("lib", "lib64"):
        for lib in ("libapexsupport.so", "libbase.so"):
            p = os.path.join(root, arch, lib)
            if os.path.lexists(p) and not os.path.exists(os.path.join(prop, arch, lib)):
                shadowed.append(f"{arch}/{lib}")
    if shadowed:
        sys.exit(f"ERROR: shadowed A16 VNDK libs remain in vendor tree: {shadowed}")

    print(
        f"VNDK33 patch summary: removed {len(removed)} shadowed VNDK libs "
        f"({', '.join(removed[:10])}{'...' if len(removed) > 10 else ''}), "
        f"restored {restored_bin} bins + {restored_lib} libs, "
        f"added {len(added_files)} files (transitive: {len(auto_copied)})."
    )
    if auto_copied:
        print(f"Auto-pulled transitive stock libs: {auto_copied}")
    return added_files


def update_fs_config(tf_dir, added_files):
    fs_cfg = os.path.join(tf_dir, "META/vendor_filesystem_config.txt")
    if not os.path.isfile(fs_cfg) or not added_files:
        return
    with open(fs_cfg, encoding="utf-8") as f:
        existing_lines = f.readlines()
    existing_paths = {line.split()[0] for line in existing_lines if line.strip()}
    new_lines = []
    for rel, mode in sorted(set(added_files)):
        vpath = f"vendor/{rel}"
        if vpath in existing_paths:
            continue
        gid = 2000 if rel.startswith("bin/") else 0
        new_lines.append(f"{vpath} 0 {gid} {mode:04o} capabilities=0x0\n")
        existing_paths.add(vpath)
    if new_lines:
        with open(fs_cfg, "a", encoding="utf-8") as f:
            f.writelines(new_lines)
        print(f"Appended {len(new_lines)} entries to {fs_cfg}")


def patch_target_files(tf_dir, top):
    vendor_dir = os.path.join(tf_dir, "VENDOR")
    if not os.path.isdir(vendor_dir):
        sys.exit(f"ERROR: VENDOR/ not found in target-files dir: {tf_dir}")
    added_files = patch_vendor_dir(vendor_dir, top)
    update_fs_config(tf_dir, added_files)

    # Remove stale vendor/vbmeta/super_empty images so `add_img_to_target_files -a`
    # rebuilds vendor.img (EROFS lz4hc) + re-signs vbmeta_vendor.img & vbmeta.img.
    images_dir = os.path.join(tf_dir, "IMAGES")
    for img in ("vendor.img", "vendor.map", "vbmeta_vendor.img", "vbmeta.img", "super_empty.img"):
        p = os.path.join(images_dir, img)
        if os.path.lexists(p):
            os.unlink(p)
            print(f"Removed stale {p} for clean add_img_to_target_files rebuild")


def patch_standalone_image(in_img, out_img, top):
    plat_fc = os.path.join(top, "system/sepolicy/private/file_contexts")
    with tempfile.TemporaryDirectory(prefix="x6525_vndk33_") as tmp:
        root = os.path.join(tmp, "v")
        subprocess.run(["fsck.erofs", f"--extract={root}", in_img], check=True)
        os.chmod(root, 0o755)
        patch_vendor_dir(root, top)

        v_fc = os.path.join(root, "etc/selinux/vendor_file_contexts")
        merged_fc = os.path.join(tmp, "merged_file_contexts")
        with open(merged_fc, "w", encoding="utf-8") as out_f:
            if os.path.isfile(plat_fc):
                with open(plat_fc, encoding="utf-8") as pf:
                    for line in pf:
                        if re.match(r"^/(vendor|\(vendor\|system/vendor\))", line):
                            out_f.write(line)
            out_f.write("\n")
            with open(v_fc, encoding="utf-8") as vf:
                out_f.write(vf.read())

        if os.path.exists(out_img):
            os.unlink(out_img)
        subprocess.run(
            [
                "mkfs.erofs",
                "-zlz4hc",
                "--all-root",
                "--mount-point=/vendor",
                f"--file-contexts={merged_fc}",
                out_img,
                root,
            ],
            check=True,
        )
        subprocess.run(["fsck.erofs", out_img], check=True)
        print(f"Repacked EROFS lz4hc vendor image -> {out_img}")


def main():
    parser = argparse.ArgumentParser(description="Fix Android 16 VNDK v33 vendor tree/image for X6525.")
    parser.add_argument("--target-files-dir", help="Unpacked target-files directory to patch VENDOR/ in-place.")
    parser.add_argument("--top", default=default_android_top(), help="Android source tree root.")
    parser.add_argument("positional", nargs="*", help="Standalone mode: <in_vendor.img> <out_vendor.img> [android_top]")
    args = parser.parse_args()

    if args.target_files_dir:
        patch_target_files(os.path.abspath(args.target_files_dir), os.path.abspath(args.top))
        return

    if len(args.positional) < 2:
        parser.error("Provide --target-files-dir <dir> OR <in_vendor.img> <out_vendor.img> [android_top]")
    in_img = os.path.abspath(args.positional[0])
    out_img = os.path.abspath(args.positional[1])
    top = os.path.abspath(args.positional[2]) if len(args.positional) >= 3 else os.path.abspath(args.top)
    patch_standalone_image(in_img, out_img, top)


if __name__ == "__main__":
    main()
