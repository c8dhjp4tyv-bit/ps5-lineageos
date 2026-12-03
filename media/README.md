# Prospero VCN decoder bridge

`prospero_avc` accepts complete H.264 access units, decodes them on the PS5 Slim's AMD VCN via Vulkan Video, and returns 8-bit NV12 planes. It rejects both an unrelated GPU and software frame output. The experimental Codec2 service in this directory exposes that backend to Android.

## Tested configuration

- AMD `1002:13db`, RADV on the PS5-specific Vulkan Video test driver. See [the Mesa experiment](../mesa/experiments/README.md) for reproducing that driver.
- FFmpeg 8.0.1 with Vulkan and `h264_vulkan` enabled. The backend uses `libavcodec` and `libavutil`; the test harness also uses `libavformat` for MP4 input. FFmpeg source and binaries are not bundled here.
- A 1920×1080, 30 fps, 8-bit H.264 High MP4 was decoded for two 120-frame passes with a drain, flush and seek to the first keyframe between them. All frames and timestamps matched the software reference on PS5 hardware.
- The same two-pass test verified on PS5 that each output frame retained the work ID and timestamp of its original input, including reordered frames and playback after flush. This lets a future Codec2 wrapper match output to the original work item.

## Native check

Compile `prospero_avc.c` and `tests/vcn_decode_check.c` for Android x86_64. Supply FFmpeg's source and configured build header paths and link the Android builds of `libavformat`, `libavcodec`, `libavutil`, plus `libvulkan`, `libm` and `libdl`. Run the resulting executable on the console with the path to the exact 120-frame MP4. It emits the SHA-256 of visible NV12 rows for both passes; compare each pass to an NV12 `framehash` from a CPU decode of the same file.

## Android MediaCodec integration (test)

`codec2/ProsperoAvcComponent.cpp` wraps the backend as Codec2 component `c2.prospero.avc.decoder`, and `service/` hosts it as a vendor AIDL `IComponentStore/default` service. The component is limited to 1080p H.264, one access unit per work item, with EOS via a flagged work item.

Verified on PS5 Slim on the earlier YV12 build: 1080p H.264 selected the Prospero codec by default and matched the CPU reference in byte-buffer, ImageReader Surface, flush/replay, and 720p-to-1080p tests. The tested 4K stream selected the software codec. These tests did not sample the video as a GPU texture.

The NV12 build also passed a GPU-backed Surface test on a physical PS5 Slim: Brave automatically selected `c2.prospero.avc.decoder` for a local 1920×1080 H.264 clip and displayed it. At the capture point Brave reported 1,589 frames presented and zero dropped in looped playback.

The [RADV and minigbm patches](../mesa/experiments/README.md) import the allocator's actual DRM format and plane layout. The device's `system_ext` init rule enables sealed memfd for Codec2 FMQ before zygote starts: the Prospero kernel has no ashmem device, and older target SDK applications otherwise try to use it. The service extends the stock Codec2 seccomp policy with the calls needed by the Vulkan path.

### Build the libraries from source

`build-ffmpeg.sh <android-tree> <work-dir>` downloads the pinned FFmpeg 8.0.1 tarball, checks its SHA-256 and the upstream signature, and builds `libavcodec`, `libavformat` and `libavutil` (LGPL, H.264 and Vulkan hardware decoding only) with the clang and NDK sysroot of the tree, then builds `libprospero_avc.so` and the `vcn_decode_check` tool. The exported symbols and dependencies of the libraries match the ones used for the console tests. Copy the three libraries and `libprospero_avc.so` to `service/test-libs/` for the steps below. The tree must have built the NDK sysroot (`m ndk`) and the Bionic start files first.

### Build the optional service

1. Stage this directory as `external/prospero-codec2` in the LineageOS tree. Place Android x86_64 builds of `libavutil.so`, `libavcodec.so`, and `libprospero_avc.so` in `service/test-libs/`. They are not in this repository.
2. Apply the linked Mesa and minigbm patches and build their Prospero targets. For a full image that includes the decoder, add `android.hardware.media.c2-prospero-test-service` to the Prospero product's `PRODUCT_PACKAGES`. Without this optional package the product still uses the Android software decoder.
3. Rebuild both `vendor` and `system_ext`; updating `vendor` alone will not install the memfd init rule.

Secure/DRM playback, 4K hardware decoding, other hardware codecs and SELinux enforcing were not verified.
