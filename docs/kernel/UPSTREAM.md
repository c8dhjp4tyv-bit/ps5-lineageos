# Kernel backport provenance

The exported patch is the Prospero backport (`524b9ed19`), not the original PS5 platform work. It applies to ACK `android17-6.18-lts` at `c22205f6c` (6.18.65).

The input patch was `linux.patch` from [ps5-linux/ps5-linux-patches at `0f615dc`](https://github.com/ps5-linux/ps5-linux-patches/blob/0f615dc9e9416179b6545714f9cf4a0a643701ab/linux.patch). The original input's SHA-256 is `2af3144528f0316cebbe7274286aa5646c7d7c8ac9d6636bcbc97fdf4a3c6251`.

Selected upstream commits from the [original patch history](https://github.com/ps5-linux/ps5-linux-patches/commits/0f615dc9e9416179b6545714f9cf4a0a643701ab/linux.patch):

| Area | Upstream author and commit |
| --- | --- |
| Initial platform patch | TheOfficialFloW — [`9b01c44`](https://github.com/ps5-linux/ps5-linux-patches/commit/9b01c44773c000fd4592f2f60d02e23e353e1a19) |
| AMDGPU HDMI sequencing | TheOfficialFloW — [`45c3a2e`](https://github.com/ps5-linux/ps5-linux-patches/commit/45c3a2ec19f68f0fad18cee65a3a2f4de972c02d) |
| AMDGPU HDMI initialization | sleirsgoevy — [`1f493df`](https://github.com/ps5-linux/ps5-linux-patches/commit/1f493df000113b014d66cf25247bcd0522320a13) |
| Salina xHCI and Bluetooth fixes | c0w-ar, with the btusb fix credited upstream to bizkut — [`498b83a`](https://github.com/ps5-linux/ps5-linux-patches/commit/498b83a4a52bd9c86d682f8a2a35386229f7a141) |
| Salina Ethernet | rmuxnet — [`643e214`](https://github.com/ps5-linux/ps5-linux-patches/commit/643e214d7bd37f292045fc0dbb821e421f7a3e47); MassZero0 — [`e00c8a7`](https://github.com/ps5-linux/ps5-linux-patches/commit/e00c8a7d380c4ba75d1fa13b53814c42891a263f) |
| Fan and LED drivers | rmuxnet — [`bf16f7e`](https://github.com/ps5-linux/ps5-linux-patches/commit/bf16f7e8b772f2a2029d1a511c475672950e20d8), [`6cfe53c`](https://github.com/ps5-linux/ps5-linux-patches/commit/6cfe53c6d35223b6802dbc639858f55b536ecff9) |
| HDMI CEC | Slip-Up — [`5618f62`](https://github.com/ps5-linux/ps5-linux-patches/commit/5618f62868a267a6be8cc2ac6d8608bb5ede5717) |
| CPU P-states | abrocoma — [`0f615dc`](https://github.com/ps5-linux/ps5-linux-patches/commit/0f615dc9e9416179b6545714f9cf4a0a643701ab) |

The table is not a complete author list or a hunk-by-hunk attribution. The pinned upstream history preserves the original commit authors, co-authorship and individual changes. The exported patch preserves in-file copyright and SPDX notices. Its own mail header identifies the backport commit author only.
