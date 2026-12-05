# PS5 LineageOS 24 port (work in progress)

Android 17 TV (`lineage_prospero-userdebug`) for the Sony PlayStation 5 Slim. This is an unofficial port.

| Hardware | Status |
| --- | --- |
| PS5 Slim | Tested on firmware 13.60, GPU `1002:13DB` |
| Original PS5 (Fat) | Untested |
| PS5 Pro | Not supported by this build; untested |

## Layout
- `device/sony/prospero/` device tree (BoardConfig, init.ps5.rc, fstab, features, sepolicy, minigbm patch)
- `vendor/sony/prospero/` generated makefiles only. The GPU firmware is not in this repo: copy
  `amdgpu/cyan_skillfish2_*.bin` from linux-firmware to `<dir>/vendor/firmware/amdgpu/` and run
  `./extract-files.py <dir>` from `device/sony/prospero/` (it finds `tools/extract-utils` relative to that directory).
- [`kernel/`](kernel/BACKPORT-NOTES.md) ACK `android17-6.18-lts` backport, baseline config, and HDMI audio patch and config fragment
- `initramfs/` stage0 init that loop-mounts the Android images from the USB disk (needs a static busybox in `stage0/bin/`)
- [`scripts/`](scripts/README.md) explicit external-disk preflight, image update, boot switch, and offline vendor image tools
- `qemu/` local test rig (needs `initcall_blacklist=mp1_init,ps5_fan_init`)
- `mesa/` meson2hermetic configs and tools that generate Soong modules for RADV (`vulkan.radv`), see `mesa/README.md`

## Working on hardware
Boot to the TV launcher in SELinux enforcing mode, GPU rendering via ANGLE and RADV, Ethernet with DHCP, wired DualSense input (including the touchpad as a mouse), and HDMI stereo audio. [Bluetooth and wireless DualSense input](kernel/BACKPORT-NOTES.md#bluetooth-bring-up) and [Wi-Fi client mode](kernel/BACKPORT-NOTES.md#wi-fi-bring-up) (WPA3, 5 GHz) work on the PS5 Slim test build. The optional [VCN Codec2 build](media/README.md) was verified on PS5 Slim: Brave automatically selected the hardware decoder and displayed a 1080p H.264 clip. [Suspend](kernel/BACKPORT-NOTES.md#suspend) to idle with power button wake-up, the [indicator light](kernel/BACKPORT-NOTES.md#indicator-light) and monitor refresh rates up to 144 Hz also work.

## Not done or not yet verified
HDMI audio hotplug, multichannel audio and passthrough, Wi-Fi hotspot and Wi-Fi Direct, Bluetooth audio, FBE, recovery/OTA, firmware/model checks, 4K hardware decoding, other hardware video codecs, and DRM playback.

## Build
In the Lineage 24 tree, run `breakfast prospero userdebug` and `m droid`. Use the default `out/`; images land in `out/target/product/prospero/`.

The Android device codename is `prospero`. Keep `androidboot.hardware=ps5` in the boot arguments: it selects `init.ps5.rc` and `fstab.ps5` and is independent of the Android product name.

See [license scope](LICENSE) and [kernel backport provenance](kernel/UPSTREAM.md) before redistributing the source.
