# ps5-linux-patches 7.3.3 -> 6.18.65 backport notes (2026-11-26)

Base: ACK `android17-6.18-lts` (`c22205f6c`), Linux 6.18.65. The exported patch and Android kernel configuration live in this directory. See [upstream provenance](UPSTREAM.md) for the input revision and original contributors.

## Hardware status (2026-11-29)

- PS5 Slim (firmware 13.60, AMD GPU `1002:13DB`): booted to LineageOS TV. amdgpu display output and ANGLE/RADV rendering, Salina Ethernet with DHCP/ADB, and wired DualSense (including pointer input) were tested.
- Original PS5: untested. PS5 Pro: not supported by this build and untested.
- Linux boot and driver probe do not imply Android feature support. HDMI recovery, Wi-Fi/Bluetooth, hardware video decoding, and suspend/resume remain unverified or unsupported on Android.

## HDMI audio

48 kHz, 16-bit stereo PCM playback was verified on PS5 Slim using a tone played through Android and heard at the monitor's headphone jack. Hotplug, other sinks, multichannel audio and passthrough have not been verified.

After applying the main PS5 backport to the ACK base, apply [`0002-sound-hda-enable-ps5-hdmi-iec958.patch`](0002-sound-hda-enable-ps5-hdmi-iec958.patch). Merge [`prospero-hdmi.config`](prospero-hdmi.config) into [`config-android-ps5-v5.config`](config-android-ps5-v5.config) with the kernel's `scripts/kconfig/merge_config.sh`, then run `make olddefconfig`. Confirm `CONFIG_SND_HDA_INTEL`, `CONFIG_SND_HDA_CODEC_HDMI_GENERIC` and `CONFIG_SND_HDA_CODEC_HDMI_ATI` are `y` before building `bzImage`.

The fragment builds the HDA controller and HDMI codecs into the kernel. The kernel patch turns on the digital output by default for the PS5 AMD HDMI controller/codec pair without changing the other converter bits or removing the mixer switch. The Android primary audio policy routes media to the corresponding ALSA PCM (`card 0, device 3`).

## Deviations from the 7.3 patch
- amdgpu_dm_connector.c / amdgpu_dm_freesync.c do not exist in 6.18: hunks folded into amdgpu_dm.c
  (function names differ: get_output_color_space, fill_hdr_info_packet, get_freesync_config_for_crtc ...).
- Link encoder has no get_hpd_state/program_hpd_filter in 6.18: added link_get_hpd_state_raw() (GPIO based)
  and used it in the USB-C work instead of link_enc->funcs->get_hpd_state(). DIFFERS from 7.3 (encoder reg read).
- handle_hpd_irq_helper() takes one arg in 6.18 (no DETECT_REASON_HPD).
- btusb: defined BTUSB_BROKEN_LE_DEFAULT_PHY/NO_AUTOSUSPEND/IFNUM_0/PAIRED_BULK_EP/MTK_NO_ISO (BIT 29..33)
  and BTUSB_NO_ISO_INTF; these are upstream 7.x flags the PS5 patch relies on.
- KVM: EFER_NDA enabled in kvm_init_efer_bits (6.18 has no kvm_caps.supported_efer_bits).
- SMU: ps5 viola path uses print_clk_levels + smu->message_map (6.18 API), not emit_clk_levels/init_msg_ctl.
- amdgpu_discovery SMU condition hunk skipped (6.18 DIRECT path has no amdgpu_dpm==1 gate).
- hdmi.c: DRM_OUTPUT_COLOR_FORMAT_* (enum, 7.x) -> DRM_COLOR_FORMAT_* (bitmask, 6.18).
- ps5-hdmi-fallback.inc: drm_atomic_commit_* -> drm_atomic_state_*.
- Build needs ../ps5-linux-patches/firmware (CONFIG_EXTRA_FIRMWARE=amdgpu/ps5_vcn.bin).

## Unverified / risk
- amdgpu_dm_connector.c hunks 11/12 (bpc/4:2:0 validation) were adapted to a different loop structure.
- dm_ps5_hdmi_enable block, USB-C work and HDMI recovery are untested on hardware.
- Ubuntu image modules are 7.3.3; a 6.18 bzImage needs matching modules + initrd.
