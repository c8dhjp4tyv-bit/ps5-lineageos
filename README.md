# LineageOS 24 for the PlayStation 5

Android 17 TV (`lineage_prospero`) for the Sony PlayStation 5 Slim. This is an
unofficial port and the home of the project: guide, manifest, scripts and tests.

| Hardware | Status |
| --- | --- |
| PS5 Slim | Tested on firmware 13.60, GPU `1002:13DB` |
| Original PS5 (Fat) | Untested |
| PS5 Pro | Not supported by this build |

## Repositories

| Repository | Path | Contents |
| --- | --- | --- |
| [android_device_sony_prospero](https://github.com/c8dhjp4tyv-bit/android_device_sony_prospero) | `device/sony/prospero` | Device tree, HALs, SELinux, A/B configuration |
| [android_kernel_sony_prospero](https://github.com/c8dhjp4tyv-bit/android_kernel_sony_prospero) | `kernel/sony/prospero` | Android Common Kernel 6.18 with the PS5 changes |
| [proprietary_vendor_sony_prospero](https://github.com/c8dhjp4tyv-bit/proprietary_vendor_sony_prospero) | `vendor/sony/prospero` | GPU firmware from linux-firmware |
| [android_external_mesa3d](https://github.com/c8dhjp4tyv-bit/android_external_mesa3d) | `external/mesa3d` | RADV for Android x86_64 |
| [android_external_ffmpeg](https://github.com/c8dhjp4tyv-bit/android_external_ffmpeg) | `external/ffmpeg` | x86_64 and Vulkan hardware decoding |
| [ps5-linux-loader](https://github.com/c8dhjp4tyv-bit/ps5-linux-loader) | | The loader, with Android A/B boot |

This repository:

- [`manifests/`](manifests/prospero.xml) local manifest for the repositories above
- [`docs/boot.md`](docs/boot.md) USB disk layout, A/B boot and installation
- [`docs/kernel/`](docs/kernel/BACKPORT-NOTES.md) kernel backport notes and provenance
- [`scripts/`](scripts/README.md) disk preparation, installation and image tools
- [`media/`](media/README.md) experimental VCN Codec2 service
- [`mesa/`](mesa/README.md) tools that generate the RADV Soong build
- `qemu/` local test rig (needs `initcall_blacklist=mp1_init,ps5_fan_init`)

## Working on hardware

Boot to the TV launcher in SELinux enforcing mode with file-based encryption.
GPU rendering via ANGLE and RADV, Ethernet, Wi-Fi client mode, Bluetooth,
wired and wireless DualSense input, HDMI audio and DualSense headset audio,
suspend with power button wake-up, the indicator light and refresh rates up to
144 Hz. A/B updates: the loader selects the slot, `update_engine` installs the
OTA, and a broken update falls back to the previous slot.

## Not done or not yet verified

Multichannel audio and passthrough, Bluetooth audio, Wi-Fi hotspot, hardware
video encoding and most decoders, DRM playback, entering recovery without
Android, and an automatic fallback after a kernel hang (needs the loader to
run again).

## Build

Copy `manifests/prospero.xml` into `.repo/local_manifests/` in a LineageOS
24 checkout. Run the following from the root of that checkout:

```sh
repo sync
patches="$PWD/device/sony/prospero/patches"
git -C frameworks/base apply "$patches/frameworks-base-usb-alsa-jack-names.patch"
git -C frameworks/native apply "$patches/frameworks-native-sensor-only-devices.patch"
git -C hardware/interfaces apply "$patches/hardware-interfaces-audio-hdmi.patch" "$patches/hardware-interfaces-audio-bus-stub.patch"
git -C external/drm_hwcomposer apply "$patches/drm-hwcomposer-boot-display-config.patch"
git -C external/minigbm apply "$patches/minigbm-amdgpu-dumb.patch"
git -C system/update_engine apply "$patches/update-engine-prefs-hard-links.patch"
git -C system/sepolicy apply "$patches/system-sepolicy-update-engine-link.patch"
git -C system/vold apply "$patches/system-vold-prospero-boot-disk.patch"
(cd device/sony/prospero && ./extract-files.py /path/to/linux-firmware)
```

`extract-files.py` generates the patched VCN firmware locally. Use a
linux-firmware checkout with `navi10_vcn.bin` revision 9.

```sh
source build/envsetup.sh
lunch lineage_prospero-cp2a-userdebug
m && m superimage otapackage
```

The default output is `out/target/product/prospero`. To isolate a clean
build from other products in the same checkout, set
`OUT_DIR=out/target/prospero-manifest` before sourcing `build/envsetup.sh`.
This keeps the path relative for Soong and lets LineageOS pass an absolute
output path to the kernel build.

See [LICENSE](LICENSE) and [kernel provenance](docs/kernel/UPSTREAM.md).
