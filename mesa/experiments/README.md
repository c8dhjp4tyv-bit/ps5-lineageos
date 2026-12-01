# Prospero Vulkan Video experiment

The PS5 Slim test uses RADV and H.264 Vulkan Video. It is not the Android default Vulkan profile and does not claim CTS compatibility. Keep the override scoped to the Prospero RADV build.

1. Generate the PS5-specific Soong files from the Mesa configuration (`video-codecs = "all_free,h264dec"`). Merge them as described in [the Mesa notes](../README.md). Do not modify the shared AOSP project arguments.
2. Apply `radv-android-vkvideo-test.patch` in `external/mesa3d`. It changes the generated Android extension table only when `PROSPERO_RADV_VIDEO_TEST=1` is set.
3. In the generated root `Android.bp`, add `-DPROSPERO_RADV_VIDEO_TEST=1` to both `mesa3d_ps5_radv_c_project_args` and `mesa3d_ps5_radv_cpp_project_args`, and nowhere else. Rebuild `vulkan.radv` for `lineage_prospero`.

Only three extra extensions are exposed: `VK_KHR_video_queue`, `VK_KHR_video_decode_queue`, and `VK_KHR_video_decode_h264`. The driver must still report the corresponding hardware capabilities. On the tested PS5 Slim, the Vulkan decode and the [experimental Codec2 wrapper](../../media/README.md) both matched the 1080p CPU reference.

## GPU-sampled video output

Apply `radv-android-ps5-ahb-yuv.patch` in the same Mesa checkout. Apply both `minigbm-ps5-linear.patch` and `minigbm-ps5-radv-metadata.patch` from `device/sony/prospero/patches/` in `external/minigbm`. Rebuild `vulkan.radv`, `gralloc.minigbm`, and `android.hardware.media.c2-prospero-test-service` for Prospero. Keep the existing AIDL allocator and `mapper.minigbm`; the legacy module is present so Mesa's existing CrOS backend can query the actual metadata on a Mapper 5 buffer. RADV uses the allocator's modifier, offsets and pitches when importing the shared video dma-buf. This is separate from reading the decoded frames on the CPU with an ImageReader.
