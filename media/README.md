# Prospero VCN decoder bridge

This is the native H.264 backend for a future Android Codec2 component, not a registered Android decoder. `prospero_avc` accepts complete AVC access units, decodes them on the PS5 Slim's AMD VCN via Vulkan Video, and returns 8-bit NV12 planes. It rejects both an unrelated GPU and software frame output.

## Tested configuration

- AMD `1002:13db`, RADV on the PS5-specific Vulkan Video test driver. See [the Mesa experiment](../mesa/experiments/README.md) for reproducing that driver.
- FFmpeg 8.0.1 with Vulkan and `h264_vulkan` enabled. The backend uses `libavcodec` and `libavutil`; the test harness also uses `libavformat` for MP4 input. FFmpeg source and binaries are not bundled here.
- A 1920×1080, 30 fps, 8-bit H.264 High MP4 was decoded for two 120-frame passes with a drain, flush and seek to the first keyframe between them. All frames and timestamps matched the software reference on PS5 hardware.
- The same two-pass test verified on PS5 that each output frame retained the work ID and timestamp of its original input, including reordered frames and playback after flush. This lets a future Codec2 wrapper match output to the original work item.

## Native check

Compile `prospero_avc.c` and `tests/vcn_decode_check.c` for Android x86_64. Supply FFmpeg's source and configured build header paths and link the Android builds of `libavformat`, `libavcodec`, `libavutil`, plus `libvulkan`, `libm` and `libdl`. Run the resulting executable on the console with the path to the exact 120-frame MP4. It emits the SHA-256 of visible NV12 rows for both passes; compare each pass to an NV12 `framehash` from a CPU decode of the same file.

## Android MediaCodec integration (test)

`codec2/ProsperoAvcComponent.cpp` wraps the backend as Codec2 component `c2.prospero.avc.decoder`, and `service/` hosts it as a vendor AIDL `IComponentStore/default` service. The component is limited to 1080p H.264, one access unit per work item, with EOS via a flagged work item.

Verified on PS5 Slim (1080p, 120 frames, explicit codec name through `MediaCodec`): all 120 frame hashes and timestamps match the software reference, and the codec reports hardware-accelerated, vendor, not software-only. The XML rank is high enough to be listed, but the stock software decoder remains the default choice; apps do not use VCN automatically yet.

The stock Codec2 sandbox blocks the Vulkan driver, so `service/android.hardware.media.c2-extended-seccomp_policy` adds the syscalls measured with `strace` on the console. For the test, the FFmpeg and backend libraries are prebuilt and staged under `service/test-libs/` (not committed). Not yet verified: output to a Surface, seeking and resolution changes, 4K, other codecs, DRM, SELinux enforcing mode, or making VCN the default decoder.
