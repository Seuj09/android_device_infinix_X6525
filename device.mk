#
# SPDX-FileCopyrightText: The LineageOS Project
# SPDX-License-Identifier: Apache-2.0
#

# Inherit full 4GB Dalvik heap profile (replaces stock Android 13 Go 128m/256m limits)
$(call inherit-product, frameworks/native/build/phone-xhdpi-4096-dalvik-heap.mk)

# APEX updates
$(call inherit-product, $(SRC_TARGET_DIR)/product/updatable_apex.mk)

# Virtual A/B
$(call inherit-product, $(SRC_TARGET_DIR)/product/virtual_ab_ota/launch_with_vendor_ramdisk.mk)
PRODUCT_VIRTUAL_AB_COMPRESSION := true

# API level
PRODUCT_SHIPPING_API_LEVEL := 33
PRODUCT_EXTRA_VNDK_VERSIONS := 33

# Dynamic partitions
PRODUCT_USE_DYNAMIC_PARTITIONS := true
PRODUCT_BUILD_CACHE_IMAGE := false

# Boot control HAL
#
# The stock vendor image already ships
# vendor/bin/hw/vendor.sprd.hardware.boot@1.2-service, which registers
# android.hardware.boot@1.2::IBootControl/default and knows the Unisoc
# bootloader/misc format. Do NOT install AOSP's
# android.hardware.boot@1.2-service here: that would be a second service for the
# same HAL instance and whichever starts first wins, with the AOSP one using
# the wrong bootloader protocol.
#
# The .recovery variant is the passthrough implementation library, not a
# service. Normal system operation talks to the stock service over HIDL, but no
# vendor service runs in recovery, so update_engine_sideload's
# IBootControl::getService() falls back to dlopen()ing
# android.hardware.boot@1.0-impl-1.2.so. Soong installs the recovery variant to
# recovery/root/system/lib64/hw, which is on recovery's linker search path.
# Without it, sideloading an OTA fails when update_engine tries to set the
# active boot slot.
PRODUCT_PACKAGES += \
    android.hardware.boot@1.2-impl.recovery

# OTA / virtual A/B
PRODUCT_PACKAGES += \
    checkpoint_gc \
    otapreopt_script \
    snapuserd \
    snapuserd.recovery \
    snapuserd.vendor_ramdisk \
    update_engine \
    update_engine_sideload \
    update_verifier

AB_OTA_POSTINSTALL_CONFIG += \
    RUN_POSTINSTALL_system=true \
    POSTINSTALL_PATH_system=system/bin/otapreopt_script \
    FILESYSTEM_TYPE_system=erofs \
    POSTINSTALL_OPTIONAL_system=true

AB_OTA_POSTINSTALL_CONFIG += \
    RUN_POSTINSTALL_vendor=true \
    POSTINSTALL_PATH_vendor=bin/checkpoint_gc \
    FILESYSTEM_TYPE_vendor=erofs \
    POSTINSTALL_OPTIONAL_vendor=true

# fastbootd
PRODUCT_PACKAGES += \
    android.hardware.fastboot@1.1-impl-mock \
    fastbootd

# Health HAL
#
# The stock vendor image ships android.hardware.health-service.example together
# with its init script and VINTF fragment (listed in proprietary-files.txt).
# That binary is built against Unisoc's healthd configuration, so keep it and do
# not install android.hardware.health@2.1-service next to it: both would
# register android.hardware.health@2.1::IHealth/default. If the stock binary is
# ever dropped from the blob list, replace this comment with
#
#     PRODUCT_PACKAGES += \
#         android.hardware.health@2.1-impl \
#         android.hardware.health@2.1-service
PRODUCT_PACKAGES += \
    android.hardware.health-service.example_recovery

# First- and second-stage fstab. Named after ro.hardware, which the bootloader
# reports as "X6525" on this device. Install to $(TARGET_COPY_OUT_VENDOR)/etc
# before inheriting X6525-vendor.mk so it wins first-copy priority over the dump
# copy and keeps second-stage mount flags in sync.
#
# Use TARGET_COPY_OUT_VENDOR_RAMDISK ("vendor_ramdisk"), not
# TARGET_VENDOR_RAMDISK_OUT: product makefiles are parsed before envsetup.mk
# defines the _OUT variables, so _OUT would expand to an empty string here.
PRODUCT_COPY_FILES += \
    $(LOCAL_PATH)/rootdir/etc/audio_effects.xml:$(TARGET_COPY_OUT_VENDOR)/etc/audio_effects.xml \
    $(LOCAL_PATH)/rootdir/etc/power_resource_file_info.xml:$(TARGET_COPY_OUT_VENDOR)/etc/power_resource_file_info.xml \
    $(LOCAL_PATH)/rootdir/etc/power_scene_config.xml:$(TARGET_COPY_OUT_VENDOR)/etc/power_scene_config.xml \
    $(LOCAL_PATH)/rootdir/etc/task_profiles.json:$(TARGET_COPY_OUT_VENDOR)/etc/task_profiles.json \
    $(LOCAL_PATH)/rootdir/etc/cgroups.json:$(TARGET_COPY_OUT_VENDOR)/etc/cgroups.json \
    $(LOCAL_PATH)/rootdir/etc/fstab.X6525:$(TARGET_COPY_OUT_VENDOR_RAMDISK)/first_stage_ramdisk/fstab.X6525 \
    $(LOCAL_PATH)/rootdir/etc/fstab.X6525:$(TARGET_COPY_OUT_RECOVERY)/root/first_stage_ramdisk/fstab.X6525 \
    $(LOCAL_PATH)/rootdir/etc/fstab.X6525:$(TARGET_COPY_OUT_VENDOR)/etc/fstab.X6525 \
    $(LOCAL_PATH)/rootdir/etc/fstab.enableswap:$(TARGET_COPY_OUT_VENDOR)/etc/fstab.enableswap \
    $(LOCAL_PATH)/rootdir/etc/init/hw/init.ram.gms.rc:$(TARGET_COPY_OUT_VENDOR)/etc/init/hw/init.ram.gms.rc \
    $(LOCAL_PATH)/rootdir/etc/init/a-x6525-face.rc:$(TARGET_COPY_OUT_VENDOR)/etc/init/a-x6525-face.rc \
    $(LOCAL_PATH)/rootdir/etc/init/x6525-perf.rc:$(TARGET_COPY_OUT_VENDOR)/etc/init/x6525-perf.rc \
    $(LOCAL_PATH)/rootdir/etc/init/x6525-pulserender.rc:$(TARGET_COPY_OUT_PRODUCT)/etc/init/x6525-pulserender.rc \
    $(LOCAL_PATH)/rootdir/etc/init/x6525-usb.rc:$(TARGET_COPY_OUT_VENDOR)/etc/init/x6525-usb.rc \
    $(LOCAL_PATH)/rootdir/bin/pulsecore-dt:$(TARGET_COPY_OUT_VENDOR)/bin/pulsecore-dt \
    $(LOCAL_PATH)/rootdir/etc/modules.load:$(TARGET_COPY_OUT_RECOVERY)/root/lib/modules/modules.load \
    $(LOCAL_PATH)/rootdir/etc/init.recovery.X6525.rc:$(TARGET_COPY_OUT_RECOVERY)/root/init.recovery.X6525.rc \
    $(LOCAL_PATH)/rootdir/etc/ueventd.X6525.rc:$(TARGET_COPY_OUT_RECOVERY)/root/ueventd.X6525.rc \
    $(LOCAL_PATH)/rootdir/etc/ueventd.module.rc:$(TARGET_COPY_OUT_RECOVERY)/root/ueventd.module.rc \
    $(LOCAL_PATH)/rootdir/bin/load_modules.sh:$(TARGET_COPY_OUT_RECOVERY)/root/system/bin/load_modules.sh \
    $(LOCAL_PATH)/prebuilts/avb/q-gsi.avbpubkey:$(TARGET_COPY_OUT_RECOVERY)/root/avb/q-gsi.avbpubkey \
    $(LOCAL_PATH)/prebuilts/avb/r-gsi.avbpubkey:$(TARGET_COPY_OUT_RECOVERY)/root/avb/r-gsi.avbpubkey \
    $(LOCAL_PATH)/prebuilts/avb/s-gsi.avbpubkey:$(TARGET_COPY_OUT_RECOVERY)/root/avb/s-gsi.avbpubkey \
    $(LOCAL_PATH)/prebuilts/avb/q-gsi.avbpubkey:$(TARGET_COPY_OUT_RECOVERY)/root/first_stage_ramdisk/avb/q-gsi.avbpubkey \
    $(LOCAL_PATH)/prebuilts/avb/r-gsi.avbpubkey:$(TARGET_COPY_OUT_RECOVERY)/root/first_stage_ramdisk/avb/r-gsi.avbpubkey \
    $(LOCAL_PATH)/prebuilts/avb/s-gsi.avbpubkey:$(TARGET_COPY_OUT_RECOVERY)/root/first_stage_ramdisk/avb/s-gsi.avbpubkey \
    $(LOCAL_PATH)/prebuilts/recovery_modules/adaptive-ts.ko:$(TARGET_COPY_OUT_RECOVERY)/root/vendor/lib/modules/adaptive-ts.ko \
    $(LOCAL_PATH)/prebuilts/recovery_modules/focaltech_ft8722.ko:$(TARGET_COPY_OUT_RECOVERY)/root/vendor/lib/modules/focaltech_ft8722.ko \
    $(LOCAL_PATH)/prebuilts/recovery_modules/omnivision_td4160.ko:$(TARGET_COPY_OUT_RECOVERY)/root/vendor/lib/modules/omnivision_td4160.ko \
    $(LOCAL_PATH)/prebuilts/recovery_modules/focaltech_ft8756_spi_ts.ko:$(TARGET_COPY_OUT_RECOVERY)/root/vendor/lib/modules/focaltech_ft8756_spi_ts.ko \
    $(LOCAL_PATH)/prebuilts/recovery_modules/nvt_nt36xxx_spi_ts.ko:$(TARGET_COPY_OUT_RECOVERY)/root/vendor/lib/modules/nvt_nt36xxx_spi_ts.ko \
    $(LOCAL_PATH)/prebuilts/recovery_modules/gpio.ko:$(TARGET_COPY_OUT_RECOVERY)/root/vendor/lib/modules/gpio.ko \
    $(LOCAL_PATH)/prebuilts/recovery_modules/tran_gesture.ko:$(TARGET_COPY_OUT_RECOVERY)/root/vendor/lib/modules/tran_gesture.ko \
    $(LOCAL_PATH)/prebuilts/firmware/hdl_firmware_00.img:$(TARGET_COPY_OUT_VENDOR_RAMDISK)/lib/firmware/hdl_firmware_00.img \
    $(LOCAL_PATH)/prebuilts/firmware/hdl_firmware_01.img:$(TARGET_COPY_OUT_VENDOR_RAMDISK)/lib/firmware/hdl_firmware_01.img \
    $(LOCAL_PATH)/prebuilts/firmware/focaltech_ts_fw.bin:$(TARGET_COPY_OUT_VENDOR_RAMDISK)/lib/firmware/focaltech_ts_fw.bin \
    $(LOCAL_PATH)/prebuilts/firmware/novatek_ts_fw.bin:$(TARGET_COPY_OUT_VENDOR_RAMDISK)/lib/firmware/novatek_ts_fw.bin \
    $(LOCAL_PATH)/prebuilts/firmware/hdl_firmware_00.img:$(TARGET_COPY_OUT_VENDOR_RAMDISK)/vendor/firmware/hdl_firmware_00.img \
    $(LOCAL_PATH)/prebuilts/firmware/hdl_firmware_01.img:$(TARGET_COPY_OUT_VENDOR_RAMDISK)/vendor/firmware/hdl_firmware_01.img \
    $(LOCAL_PATH)/prebuilts/firmware/focaltech_ts_fw.bin:$(TARGET_COPY_OUT_VENDOR_RAMDISK)/vendor/firmware/focaltech_ts_fw.bin \
    $(LOCAL_PATH)/prebuilts/firmware/novatek_ts_fw.bin:$(TARGET_COPY_OUT_VENDOR_RAMDISK)/vendor/firmware/novatek_ts_fw.bin \
    $(LOCAL_PATH)/prebuilts/firmware/hdl_firmware_00.img:$(TARGET_COPY_OUT_RECOVERY)/root/lib/firmware/hdl_firmware_00.img \
    $(LOCAL_PATH)/prebuilts/firmware/hdl_firmware_01.img:$(TARGET_COPY_OUT_RECOVERY)/root/lib/firmware/hdl_firmware_01.img \
    $(LOCAL_PATH)/prebuilts/firmware/focaltech_ts_fw.bin:$(TARGET_COPY_OUT_RECOVERY)/root/lib/firmware/focaltech_ts_fw.bin \
    $(LOCAL_PATH)/prebuilts/firmware/novatek_ts_fw.bin:$(TARGET_COPY_OUT_RECOVERY)/root/lib/firmware/novatek_ts_fw.bin \
    $(LOCAL_PATH)/prebuilts/firmware/hdl_firmware_00.img:$(TARGET_COPY_OUT_RECOVERY)/root/vendor/firmware/hdl_firmware_00.img \
    $(LOCAL_PATH)/prebuilts/firmware/hdl_firmware_01.img:$(TARGET_COPY_OUT_RECOVERY)/root/vendor/firmware/hdl_firmware_01.img \
    $(LOCAL_PATH)/prebuilts/firmware/focaltech_ts_fw.bin:$(TARGET_COPY_OUT_RECOVERY)/root/vendor/firmware/focaltech_ts_fw.bin \
    $(LOCAL_PATH)/prebuilts/firmware/novatek_ts_fw.bin:$(TARGET_COPY_OUT_RECOVERY)/root/vendor/firmware/novatek_ts_fw.bin

# GSI AVB keys in vendor_ramdisk (/avb)
PRODUCT_PACKAGES += \
    x6525_q-gsi.avbpubkey \
    x6525_r-gsi.avbpubkey \
    x6525_s-gsi.avbpubkey

# Overlays & ANGLE-Next (system ANGLE libs from base_system.mk + settings/GameSpace picker)
DEVICE_PACKAGE_OVERLAYS += $(LOCAL_PATH)/overlay

PRODUCT_PACKAGES += \
    ANGLE_settings \
    BluetoothOverlayX6525 \
    TetheringOverlayX6525 \
    WifiOverlayX6525

# HALs / vendor services (matching stock lazy/binder behavior)
PRODUCT_PACKAGES += \
    android.hardware.cas@1.2-service-lazy \
    android.hardware.hardware_keystore.xml \
    libwifi-hal \
    libwpa_client \
    vndservice \
    vndservicemanager

# Product characteristics
PRODUCT_CHARACTERISTICS := default

# Prebuilt Helix kernel omits CONFIG_AUDIT and sets CONFIG_IP6_NF_NAT/CONFIG_SYSVIPC,
# which conflicts with FCM level 6 kernel config requirements during OTA/VINTF check.
PRODUCT_OTA_ENFORCE_VINTF_KERNEL_REQUIREMENTS := false

# Inherit the proprietary files
$(call inherit-product, vendor/infinix/X6525/X6525-vendor.mk)
