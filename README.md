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

```sh
cp manifests/prospero.xml <lineage>/.repo/local_manifests/
repo sync
cd device/sony/prospero && ./extract-files.py <linux-firmware> && cd -
breakfast prospero userdebug
m && m superimage && m otapackage
```

`extract-files.py` creates the patched VCN firmware, which cannot be
redistributed. The patches in `device/sony/prospero/patches` still have to be
applied to their projects.

See [LICENSE](LICENSE) and [kernel provenance](docs/kernel/UPSTREAM.md).
