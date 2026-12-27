#
# SPDX-FileCopyrightText: The LineageOS Project
# SPDX-License-Identifier: Apache-2.0
#

DEVICE_PATH := device/infinix/X6525

# ----------------------------------------------------------------------------
# Architecture
# ----------------------------------------------------------------------------
# Unisoc T606 (ums9230): 2x Cortex-A75 + 6x Cortex-A55 (ARMv8.2-A + LSE + FP16 + DotProd)
TARGET_ARCH := arm64
TARGET_ARCH_VARIANT := armv8-2a-dotprod
TARGET_CPU_ABI := arm64-v8a
TARGET_CPU_ABI2 :=
TARGET_CPU_VARIANT := cortex-a55
TARGET_CPU_VARIANT_RUNTIME := cortex-a75

TARGET_2ND_ARCH := arm
TARGET_2ND_ARCH_VARIANT := armv8-2a
TARGET_2ND_CPU_ABI := armeabi-v7a
TARGET_2ND_CPU_ABI2 := armeabi
TARGET_2ND_CPU_VARIANT := cortex-a55
TARGET_2ND_CPU_VARIANT_RUNTIME := cortex-a55

# ----------------------------------------------------------------------------
# Platform
# ----------------------------------------------------------------------------
TARGET_BOARD_PLATFORM := ums9230
TARGET_BOOTLOADER_BOARD_NAME := ums9230
TARGET_NO_BOOTLOADER := true
TARGET_OTA_ASSERT_DEVICE := X6525,Infinix-X6525

# Treble / API levels
BOARD_SHIPPING_API_LEVEL := 33
VENDOR_SECURITY_PATCH := 2024-05-05

# ----------------------------------------------------------------------------
# Display
# ----------------------------------------------------------------------------
TARGET_SCREEN_DENSITY := 320

# ----------------------------------------------------------------------------
# A/B and virtual A/B
# ----------------------------------------------------------------------------
AB_OTA_UPDATER := true

AB_OTA_PARTITIONS += \
    boot \
    dtbo \
    odm \
    product \
    system \
    system_ext \
    vbmeta \
    vbmeta_system \
    vbmeta_vendor \
    vendor \
    vendor_boot \
    vendor_dlkm

# ----------------------------------------------------------------------------
# Boot image / GKI
# ----------------------------------------------------------------------------
BOARD_BOOT_HEADER_VERSION := 4
BOARD_KERNEL_BASE := 0x00000000
BOARD_KERNEL_PAGESIZE := 4096
BOARD_KERNEL_OFFSET := 0x00008000
BOARD_RAMDISK_OFFSET := 0x05400000
BOARD_KERNEL_TAGS_OFFSET := 0x00000100
BOARD_DTB_OFFSET := 0x01f00000
BOARD_KERNEL_CMDLINE := console=ttyS1,115200n8 loglevel=1 quiet initcall_debug=0 workqueue.power_efficient=1 nokaslr kpti=0 arm64.nomte arm64.nobti arm64.nopauth panic=5 oops=panic androidboot.selinux=permissive enforcing=0
BOARD_KERNEL_IMAGE_NAME := Image
BOARD_RAMDISK_USE_LZ4 := true
BOARD_MKBOOTIMG_ARGS += \
    --header_version $(BOARD_BOOT_HEADER_VERSION) \
    --ramdisk_offset $(BOARD_RAMDISK_OFFSET) \
    --tags_offset $(BOARD_KERNEL_TAGS_OFFSET) \
    --dtb_offset $(BOARD_DTB_OFFSET)

# This is an Android 13 GKI device: the kernel lives in boot.img, the vendor
# ramdisk + DTB live in vendor_boot.img, and recovery is packed into the
# vendor ramdisk alongside GSI AVB keys so first_stage_mount can verify or
# mount stock/Treble GSIs cleanly.
BOARD_USES_GENERIC_KERNEL_IMAGE := true
BOARD_MOVE_RECOVERY_RESOURCES_TO_VENDOR_BOOT := true
BOARD_INCLUDE_RECOVERY_RAMDISK_IN_VENDOR_BOOT := true
BOARD_INCLUDE_DTB_IN_BOOTIMG := true
BOARD_MOVE_GSI_AVB_KEYS_TO_VENDOR_BOOT := true

# ----------------------------------------------------------------------------
# Kernel
# ----------------------------------------------------------------------------
# Prebuilt Linux 5.15.178 ThinLTO GKI kernel artifacts are used by default.
# Populate prebuilts/ (kernel, dtb/dtb.dtb, dtbo.img, modules/*.ko,
# recovery_modules/, firmware/*) before building; see prebuilts/README.md.
#
# To build the Linux 5.15.178 GKI kernel from source instead, clone the kernel
# to kernel/infinix/X6525, set TARGET_FORCE_PREBUILT_KERNEL := false and drop
# the BOARD_PREBUILT_DTBIMAGE_DIR line. Building the Unisoc 5.15 GKI kernel and
# its out-of-tree modules inside the Android build is fragile; most builders
# compile out-of-tree via build_x6525_515.sh (merging AOSP common gki_defconfig
# with sprd_gki_x6525.fragment, clang r450784e) and keep the prebuilt path.
# See prebuilts/README.md.
TARGET_FORCE_PREBUILT_KERNEL := true
ifeq ($(TARGET_FORCE_PREBUILT_KERNEL),true)
TARGET_PREBUILT_KERNEL := $(DEVICE_PATH)/prebuilts/kernel
BOARD_PREBUILT_DTBIMAGE_DIR := $(DEVICE_PATH)/prebuilts/dtb
BOARD_PREBUILT_DTBOIMAGE := $(DEVICE_PATH)/prebuilts/dtbo.img
else
TARGET_KERNEL_SOURCE := kernel/infinix/X6525
# gki_defconfig comes from AOSP common kernel + sprd_gki_x6525.fragment
# (normally merged & built out-of-tree via build_x6525_515.sh).
TARGET_KERNEL_CONFIG := gki_defconfig
TARGET_KERNEL_ADDITIONAL_CONFIG := sprd_gki_x6525.fragment
TARGET_KERNEL_CLANG_COMPILE := true
TARGET_KERNEL_CLANG_VERSION := r450784e
BOARD_KERNEL_SEPARATED_DTBO := true
endif

# ----------------------------------------------------------------------------
# Partitions
# ----------------------------------------------------------------------------
BOARD_FLASH_BLOCK_SIZE := 262144  # BOARD_KERNEL_PAGESIZE * 64

BOARD_BOOTIMAGE_PARTITION_SIZE := 67108864
BOARD_DTBOIMG_PARTITION_SIZE := 8388608
BOARD_VENDOR_BOOTIMAGE_PARTITION_SIZE := 104857600

# Verified against `lpdump` from the device (`super` = 5242880000 bytes,
# `group_unisoc_a` max = 5240782848 bytes).
BOARD_SUPER_PARTITION_SIZE := 5242880000
BOARD_SUPER_PARTITION_GROUPS := group_unisoc
BOARD_GROUP_UNISOC_PARTITION_LIST := \
    system \
    system_ext \
    vendor \
    product \
    odm \
    vendor_dlkm
BOARD_GROUP_UNISOC_SIZE := 5240782848

# ----------------------------------------------------------------------------
# Filesystems
# ----------------------------------------------------------------------------
BOARD_SYSTEMIMAGE_FILE_SYSTEM_TYPE := erofs
BOARD_SYSTEM_EXTIMAGE_FILE_SYSTEM_TYPE := erofs
BOARD_VENDORIMAGE_FILE_SYSTEM_TYPE := erofs
BOARD_PRODUCTIMAGE_FILE_SYSTEM_TYPE := erofs
BOARD_ODMIMAGE_FILE_SYSTEM_TYPE := erofs
BOARD_VENDOR_DLKMIMAGE_FILE_SYSTEM_TYPE := erofs
BOARD_EROFS_COMPRESSOR := lz4hc

TARGET_USERIMAGES_USE_EXT4 := true
TARGET_USERIMAGES_USE_F2FS := true
BOARD_USERDATAIMAGE_FILE_SYSTEM_TYPE := f2fs
PRODUCT_FS_COMPRESSION := 1

TARGET_COPY_OUT_VENDOR := vendor
TARGET_COPY_OUT_PRODUCT := product
TARGET_COPY_OUT_SYSTEM_EXT := system_ext
TARGET_COPY_OUT_ODM := odm
TARGET_COPY_OUT_VENDOR_DLKM := vendor_dlkm
BOARD_USES_METADATA_PARTITION := true
BOARD_CACHEIMAGE_FILE_SYSTEM_TYPE := ext4
BOARD_ROOT_EXTRA_FOLDERS += tranfs blackbox

# ----------------------------------------------------------------------------
# Recovery
# ----------------------------------------------------------------------------
TARGET_RECOVERY_FSTAB := $(DEVICE_PATH)/rootdir/etc/fstab.X6525
TARGET_RECOVERY_PIXEL_FORMAT := RGBX_8888
BOARD_DO_NOT_STRIP_VENDOR_RAMDISK_MODULES := true
BOARD_VENDOR_RAMDISK_KERNEL_MODULES := $(wildcard $(DEVICE_PATH)/prebuilts/modules/*.ko)
ifeq ($(TARGET_FORCE_PREBUILT_KERNEL),true)
ifeq ($(strip $(BOARD_VENDOR_RAMDISK_KERNEL_MODULES)),)
$(error X6525: $(DEVICE_PATH)/prebuilts/modules/*.ko is empty while TARGET_FORCE_PREBUILT_KERNEL=true; populate prebuilts/ per $(DEVICE_PATH)/prebuilts/README.md before building)
endif
endif
BOARD_VENDOR_RAMDISK_KERNEL_MODULES_LOAD := $(strip $(shell cat $(DEVICE_PATH)/rootdir/etc/modules.load))
BOARD_VENDOR_RAMDISK_RECOVERY_KERNEL_MODULES_LOAD := $(strip $(shell cat $(DEVICE_PATH)/rootdir/etc/modules.load.recovery))
BOARD_DO_NOT_STRIP_RECOVERY_MODULES := true
BOARD_RECOVERY_KERNEL_MODULES := $(BOARD_VENDOR_RAMDISK_KERNEL_MODULES)
BOARD_RECOVERY_KERNEL_MODULES_LOAD := $(BOARD_VENDOR_RAMDISK_RECOVERY_KERNEL_MODULES_LOAD)

# ----------------------------------------------------------------------------
# Verified boot
# ----------------------------------------------------------------------------
BOARD_AVB_ENABLE := true
# --flags 3 == disable verity + disable verification. Fine for a custom ROM;
# the bootloader is unlocked anyway. Keep --flags 3 ONLY on top-level vbmeta:
# chained vbmeta_system/vbmeta_vendor descriptors must carry flags 0 per
# libavb/avb_slot_verify.c.
BOARD_AVB_MAKE_VBMETA_IMAGE_ARGS += --flags 3

BOARD_AVB_VBMETA_SYSTEM := system system_ext product
BOARD_AVB_VBMETA_SYSTEM_KEY_PATH := external/avb/test/data/testkey_rsa4096.pem
BOARD_AVB_VBMETA_SYSTEM_ALGORITHM := SHA256_RSA4096
BOARD_AVB_VBMETA_SYSTEM_ROLLBACK_INDEX := $(PLATFORM_SECURITY_PATCH_TIMESTAMP)
BOARD_AVB_VBMETA_SYSTEM_ROLLBACK_INDEX_LOCATION := 1

BOARD_AVB_VBMETA_VENDOR := vendor odm vendor_dlkm
BOARD_AVB_VBMETA_VENDOR_KEY_PATH := external/avb/test/data/testkey_rsa4096.pem
BOARD_AVB_VBMETA_VENDOR_ALGORITHM := SHA256_RSA4096
BOARD_AVB_VBMETA_VENDOR_ROLLBACK_INDEX := $(PLATFORM_SECURITY_PATCH_TIMESTAMP)
BOARD_AVB_VBMETA_VENDOR_ROLLBACK_INDEX_LOCATION := 2

# ----------------------------------------------------------------------------
# Properties
# ----------------------------------------------------------------------------
TARGET_SYSTEM_PROP += $(DEVICE_PATH)/system.prop
TARGET_VENDOR_PROP += $(DEVICE_PATH)/vendor.prop
TARGET_PRODUCT_PROP += $(DEVICE_PATH)/product.prop
TARGET_SYSTEM_EXT_PROP += $(DEVICE_PATH)/system_ext.prop
TARGET_ODM_PROP += $(DEVICE_PATH)/odm.prop

# ----------------------------------------------------------------------------
# Wi-Fi
# ----------------------------------------------------------------------------
WIFI_MULTIPLE_VENDOR_HALS := true
WIFI_AVOID_IFACE_RESET_MAC_CHANGE := true
WIFI_HIDL_UNIFIED_SUPPLICANT_SERVICE_RC_ENTRY := true

# ----------------------------------------------------------------------------
# VINTF
# ----------------------------------------------------------------------------
DEVICE_MANIFEST_FILE += \
    $(DEVICE_PATH)/manifest.xml \
    vendor/infinix/X6525/proprietary/vendor/etc/vintf/manifest/android.hardware.biometrics.fingerprint@2.1-service.xml \
    vendor/infinix/X6525/proprietary/vendor/etc/vintf/manifest/android.hardware.drm-service.clearkey.xml \
    vendor/infinix/X6525/proprietary/vendor/etc/vintf/manifest/android.hardware.gatekeeper@1.0-service.trusty.xml \
    vendor/infinix/X6525/proprietary/vendor/etc/vintf/manifest/android.hardware.health-service.example.xml \
    vendor/infinix/X6525/proprietary/vendor/etc/vintf/manifest/android.hardware.sensors-multihal.xml \
    vendor/infinix/X6525/proprietary/vendor/etc/vintf/manifest/android.hardware.usb-service.example.xml \
    vendor/infinix/X6525/proprietary/vendor/etc/vintf/manifest/android.hardware.wifi.hostapd.xml \
    vendor/infinix/X6525/proprietary/vendor/etc/vintf/manifest/bluetooth_audio.xml \
    vendor/infinix/X6525/proprietary/vendor/etc/vintf/manifest/face-default.xml \
    vendor/infinix/X6525/proprietary/vendor/etc/vintf/manifest/power.stats-default.xml
DEVICE_MATRIX_FILE += $(DEVICE_PATH)/compatibility_matrix.xml
DEVICE_FRAMEWORK_COMPATIBILITY_MATRIX_FILE += $(DEVICE_PATH)/framework_compatibility_matrix.xml
ODM_MANIFEST_FILES += $(DEVICE_PATH)/odm_manifest.xml

# ----------------------------------------------------------------------------
# SELinux
# ----------------------------------------------------------------------------
# PulseCore sysfs (/sys/kernel/pulsecore/*) labels & system_server/vendor_init rules.
SYSTEM_EXT_PRIVATE_SEPOLICY_DIRS += $(DEVICE_PATH)/sepolicy/private
# SELinux / Broken flags
SELINUX_IGNORE_NEVERALLOWS := true
BUILD_BROKEN_ELF_PREBUILT_PRODUCT_COPY_FILES := true

# ----------------------------------------------------------------------------
# Vendor
# ----------------------------------------------------------------------------
include vendor/infinix/X6525/BoardConfigVendor.mk
