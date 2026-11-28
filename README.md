# PS5 LineageOS 24 port (work in progress)

Android 17 TV (`lineage_ps5-userdebug`) on a jailbroken PS5 Slim (FW 13.60, GPU 1002:13DB, Linux loader).
Boots to the TV launcher on real hardware. Not official, not shippable yet.

## Layout
- `device/sony/ps5/` device tree (BoardConfig, init.ps5.rc, fstab, features, sepolicy, minigbm patch)
- `vendor/sony/ps5/` makefiles only. Firmware blobs and `adb_keys` are not in this repo:
  put `cyan_skillfish2_*.bin` (linux-firmware) and the NXP `pcieuartiw620_combo_v1.bin` under
  `vendor/sony/ps5/proprietary/vendor/firmware/...`, and your own adb public key in `vendor/sony/ps5/adb_keys`.
- `kernel/` ACK android17-6.18-lts + one PS5 platform patch, config v5, backport notes
- `initramfs/` stage0 init that loop-mounts the Android images from the USB disk (needs a static busybox in `stage0/bin/`)
- `scripts/` disk layout, install, boot switch, vendor.img patch helper
- `qemu/` test rig (needs `initcall_blacklist=mp1_init,ps5_fan_init`)
- `mesa/` meson2hermetic configs and tools that generate Soong modules for RADV (`vulkan.radv`), see `mesa/README.md`

## Working on hardware
Boot, SurfaceFlinger (software rendering via ANGLE + SwiftShader), Ethernet with DHCP and adb over TCP, TV launcher.

## Not done
GPU acceleration (RADV integration in progress), HDMI audio, USB input/DualSense, Wi-Fi/Bluetooth, real suspend,
SELinux enforcing, FBE, recovery/OTA, firmware/model checks, video codecs.

## Build
Lineage 24 tree, then `breakfast ps5 userdebug` and `m droid`. Use the default `out/`.
