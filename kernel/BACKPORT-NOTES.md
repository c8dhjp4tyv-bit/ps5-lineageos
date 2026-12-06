# ps5-linux-patches 7.3.3 -> 6.18.65 backport notes (2026-11-26)

Base: ACK `android17-6.18-lts` (`c22205f6c`), Linux 6.18.65. The exported patch and Android kernel configuration live in this directory. See [upstream provenance](UPSTREAM.md) for the input revision and original contributors.

## Hardware status (2026-12-02)

- PS5 Slim (firmware 13.60, AMD GPU `1002:13DB`): booted to LineageOS TV. amdgpu display output and ANGLE/RADV rendering, Salina Ethernet with DHCP/ADB, and wired DualSense (including pointer input) were tested.
- Original PS5: untested. PS5 Pro: not supported by this build and untested.
- Android Bluetooth, wireless DualSense input and Wi-Fi client mode were tested on PS5 Slim; Bluetooth audio, Wi-Fi hotspot, HDMI recovery, and real suspend with wake-up remain unverified; the device suspend phase passes (see [suspend](#suspend)). The optional [VCN Codec2 build](../media/README.md) has been tested on PS5 Slim.

## HDMI audio

48 kHz, 16-bit stereo PCM playback was verified on PS5 Slim using a tone played through Android and heard at the monitor's headphone jack. Hotplug, other sinks, multichannel audio and passthrough have not been verified.

After applying the main PS5 backport to the ACK base, apply [`0002-sound-hda-enable-ps5-hdmi-iec958.patch`](0002-sound-hda-enable-ps5-hdmi-iec958.patch). Merge [`prospero-hdmi.config`](prospero-hdmi.config) into [`config-android-ps5-v5.config`](config-android-ps5-v5.config) with the kernel's `scripts/kconfig/merge_config.sh`, then run `make olddefconfig`. Confirm `CONFIG_SND_HDA_INTEL`, `CONFIG_SND_HDA_CODEC_HDMI_GENERIC` and `CONFIG_SND_HDA_CODEC_HDMI_ATI` are `y` before building `bzImage`.

The fragment builds the HDA controller and HDMI codecs into the kernel. The kernel patch turns on the digital output by default for the PS5 AMD HDMI controller/codec pair without changing the other converter bits or removing the mixer switch. The Android primary audio policy routes media to the corresponding ALSA PCM (`card 0, device 3`).

## Bluetooth bring-up

The PS5 Slim's `0e8d:3603` MediaTek controller enumerates on USB. [`prospero-bluetooth.config`](prospero-bluetooth.config) builds Bluetooth, rfkill and UHID in and `btusb` as a module. The device loads `btusb` from `/vendor/lib/modules` at `early-boot`, and the driver reads `mediatek/BT_RAM_CODE_MT7961_1_2_hdr.bin` from `/vendor/firmware`.

A built-in `btusb` is not reliable: init frees the ramdisk when it switches root to `/system`, so a probe that comes after that cannot find firmware placed in the initrd. On a slower disk the probe lost this race and the firmware load failed with `-2`.

The first test boot loaded the MT7961 firmware but bound both interface 0 and interface 3 of the same USB device. The second instance, `hci1`, timed out on HCI Reset. Apply [`0003-Bluetooth-btusb-resolve-quirks-before-checking-interface.patch`](0003-Bluetooth-btusb-resolve-quirks-before-checking-interface.patch): the probe now resolves USB device quirks before checking `BTUSB_IFNUM_0`, which is already set for this MediaTek device by the PS5 backport.

The Android device makefile installs the default AIDL Bluetooth HAL, the Bluetooth and BLE feature declarations, and enables the HID Host profile. The single-HCI test boot verified `hci0` and Android HCI access. The DualSense reached the HID profile, but Android could not forward reports to the kernel because the old config left `UHID` as an unloaded module. The fragment now builds UHID in, so the stock Android `/dev/uhid` permission and labeling rules can take effect. Wireless DualSense input worked on the UHID test build according to the console operator; the Bluetooth input bus was not subsequently verified over ADB.

## Wi-Fi bring-up

The PS5 Slim's internal MediaTek MT7961 (`14c3:7961`, PCI function `40:00.7`) works as an Android client with the following setup. Built into the kernel (see [`prospero-wifi.config`](prospero-wifi.config)): cfg80211, mac80211 and signed regulatory-database verification. Built as modules: `mt76`, `mt76-connac-lib`, `mt792x-lib`, `mt7921-common` and `mt7921e`. Embed the MT7961 Wi-Fi RAM and ROM-patch images (both the `1` and `1a` variants) plus `regulatory.db` and `regulatory.db.p7s` from linux-firmware and wireless-regdb through `CONFIG_EXTRA_FIRMWARE`, alongside the existing entries. Do not disable `CONFIG_CFG80211_REQUIRE_SIGNED_REGDB` and do not add firmware blobs to this repository.

Apply [`0005-wifi-mt7921-disable-firmware-pm-on-PS5.patch`](0005-wifi-mt7921-disable-firmware-pm-on-PS5.patch), which backports [PS5 Linux's fix](https://github.com/ps5-linux/ps5-linux-patches/pull/89). With firmware power saving enabled the driver stops at `driver own failed` (`LPCTL` stays `0x4`), as also [reported upstream](https://github.com/ps5-linux/ps5-linux-loader/issues/70). The driver must be loaded after boot: a built-in driver failed the same handshake on this console even with the probe deferred until the Sony SPCIE function was ready.

Package the five modules and their `depmod` output in `/vendor/lib64/prospero-wifi`, and install [`wifi/init.prospero.wifi-modules.rc`](../device/sony/prospero/wifi/init.prospero.wifi-modules.rc) only for builds that carry that bundle. It loads `mt7921e disable_aspm=1` once Android has booted. The module bundle must come from the same kernel build, because the modules are version-checked. `device.mk` installs the supplicant, the Wi-Fi feature declaration and its data directories, but does not package the modules.

Android uses the stock vendor AIDL `wpa_supplicant` and nl80211 on `wlan0`, with no chipset-specific vendor HAL, so the framework logs harmless errors for HAL-only calls such as suspend optimizations. TV Settings hides the network list while Ethernet is connected unless `settings put global wifi_always_requested 1` is set.

Verified on a PS5 Slim, firmware 13.60, with Ethernet also connected:
- the driver loaded after boot, negotiated firmware (ASIC `79610010`) and created `wlan0`;
- scanning listed 2.4 GHz and 5 GHz networks, and the console associated with a WPA3 (SAE) network at 5 GHz, 802.11ax, receiving an IPv4 lease;
- Android's own connectivity probes through `wlan0` passed (DNS, HTTP and HTTPS 204) and marked the network validated;
- an 80 MB file moved over ADB-over-Wi-Fi in both directions with identical SHA-256, and a one-minute soak produced no driver errors, crashes or Bluetooth faults, with Bluetooth active.

Not verified: throughput without Ethernet attached (the PS5's Ethernet link stayed up when the sharing host dropped it), 2.4 GHz association, WPA2, hotspot, Wi-Fi Direct and suspend. Bluetooth audio is separate and also unverified.

## Suspend

Apply [`0006`](0006-ps5-spcie-keep-bus-mastering-across-suspend.patch) to [`0009`](0009-wifi-mt7921-keep-host-ownership-in-suspend-on-PS5.patch) after `0005`. Each one fixes a failure seen with `pm_test=devices` (s2idle only) on PS5 Slim:

- `0006`: without PM callbacks the PCI core cleared bus mastering on the Sony ICC function, so the fan's suspend and resume ICC calls timed out after 12 s each (`-110`).
- `0007`: the Salina Ethernet MAC kept its DMA running and the southbridge reported `rx-axi` errors.
- `0008`: the Salina xHCI's software event poller kept accessing the halted controller.
- `0009`: handing the MT7921 to its firmware on suspend failed `HIF_CTRL` (about every second run) or, once the Bluetooth function was asleep, hung the console.

With all four, 12 of 12 runs passed: six with every device suspended in order and the Bluetooth USB device removed (each such run had hung before) and six with the defaults.

[`0011`](0011-ps5-spcie-wake-on-power-button.patch) wakes the console from a real s2idle with the power button: the EMC reports presses over ICC, so the ICC interrupt stays on during sleep and only a power button press counts as a wakeup event. Arming it with `enable_irq_wake()` instead woke the console within a second, on the HDMI notification sent when the display turns off. On PS5 Slim, Android suspended after the power button turned the screen off (orange light) and resumed on the next press; the 12-run test above passed again. With a DualSense connected, Android suspends only with [`0012`](0012-HID-playstation-filter-idle-stick-noise.patch), which filters the one-step noise of idle sticks, and [`frameworks-native-sensor-only-devices.patch`](../device/sony/prospero/patches/frameworks-native-sensor-only-devices.patch), which keeps the controller's motion sensor node (about 1,450 events per second) closed until an app enables a sensor. Verified on PS5 Slim with a wired DualSense: suspend on the power button, resume on the next press.

## Indicator light

Apply [`0010-ps5-led-sleep-indicator-and-brightness.patch`](0010-ps5-led-sleep-indicator-and-brightness.patch) and merge [`prospero-led.config`](prospero-led.config). The light shows steady orange while the console sleeps and returns to its previous state on resume. The preset animations do not run on PS5 Slim, so steady presets now scale with LED brightness and the `pattern` trigger pulses them. `init.ps5.rc` pulses blue while Android boots and switches to white once it has booted. Verified on PS5 Slim, including orange during a 15 s `pm_test=devices` run.

## Thermal and fan

`fan.c` loads the board's servo table at boot as the console firmware does, then applies its own quieter curve and drives the fan from the EMC temperatures. Leaving the EMC in its auto mode was tried: with the SoC at 85 °C the fan stayed at its idle duty, so the console firmware evidently feeds the servo in a way this driver does not reproduce yet. Until that is understood the driver keeps controlling the fan. `gpufreq.c` sets the GPU clock through the SMU. Its OPP table is a list of 125 MHz steps from 500 MHz to the board maximum (the stock clock): the SMU takes any clock in that range, and the steps only give the devfreq governor and `trans_stat` a bounded set of levels. A separate integral loop caps the clock to hold the SoC at `ps5_gpufreq.temp_limit` (85 °C by default) and reports whether the cap is active in `thermal_throttled` ([`0014`](0014-ps5-gpufreq-report-thermal-throttling.patch)), which the thermal HAL reads. [`0015`](0015-drm-amdgpu-gfx10-drop-the-ps5-harvested-cu-unlock.patch) removes an experimental option that enabled fused-off compute units.

## A/B bootstrap kexec

[`0016`](0016-mm-cma-check-area-before-gcma-flags.patch) moves the null/empty CMA-area check before the GCMA flag dereference in `__cma_alloc()`. Without a reserved default CMA area, `kexec_file_load()` reaches this path and panics instead of falling back to ordinary memory placement. The panic was reproduced in QEMU; PS5 kexec and hardware reinitialization still require separate testing. No clock settings or loader code are changed.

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
