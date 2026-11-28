# device/sony/ps5 (skeleton, untested)

Kernel: android17-6.18-lts + PS5 backport (branch ps5-ack in ~/ps5/linux-6.18).
Boot: PS5 loader -> bzImage + initrd.img + cmdline.txt (no boot.img).

Known gaps
- external/mesa3d in lineage-24.0 has no radeonsi/amd Soong modules (only llvmpipe, zink, virgl...).
  Stage 1: software GL (llvmpipe/SwiftShader) with drm_hwcomposer + minigbm over amdgpu KMS.
  Stage 2: add radeonsi to the Mesa Android build.
- Needs an initramfs that mounts system/vendor/userdata from the USB disk (not written yet).
- Wi-Fi (mt7921e) and mts ethernet need HAL glue; fan/CEC/LED are kernel-only.
- Out dir must NOT be the M20 tree out/; use OUT_DIR on a disk with 60+ GB free.
