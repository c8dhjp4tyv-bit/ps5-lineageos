# PS5 boot files

## Status: native loader A/B proposed, not implemented

Do not flash or repartition for the current kexec prototype. The Android-side
A/B groundwork builds, but native loader selection is the preferred production
direction and requires a separate user decision. No loader code was changed,
built or run for this work. Disk scripts require an explicit experimental
opt-in in addition to their destructive-operation confirmations.

The proposed opt-in Linux-loading branch would discover the boot disk's GPT,
read standard AOSP boot-control metadata from misc, validate and load raw
`boot_a`/`boot_b` Android images, and persist a trial-attempt decrement before
arming the existing Linux wake/staging path. A kernel that panics before initrd
would therefore consume an attempt on each subsequent loader run; exhausted
trials would select the previous successful slot. This keeps the stock Android
BootControl HAL, update_engine and Lineage Updater. Exploit/HV-defeat and
existing distro paths must remain unchanged. An absent explicit marker must
leave all existing behavior byte-for-byte equivalent in effect.

The feasibility gate is PS5 OS raw USB I/O: the current loader has no GPT,
Android boot-image or BCB implementation. FAT mount-to-raw-disk mapping,
logical sector size, bounded reads, durable misc writes/flush/readback and
privileges need confirmation. Do not assume a FreeBSD-style device path exists
or can safely be written. Keep firmware dumping/appending associated with a FAT
cache directory, not the raw boot partition. Reject unknown/corrupt metadata,
ambiguous disks, invalid GPT/image bounds and failed durable writes. Never
fall back across an in-progress Virtual A/B merge.

If upstream rejects this generic opt-in feature, a maintained loader fork is a
possible cost, not a silent dependency. The unchanged-loader fallback is
per-slot FAT files plus `path-override.txt`; it requires Android-side activation
and cancellation integration and a slot-identification mechanism. It cannot
provide automatic rollback from a kernel that panics before initrd, and FAT
rename/fsync does not make pointer updates and misc metadata one transaction.
It is not equivalent to complete Android bootloader A/B semantics.

The existing sonic ELF contains `path-override.txt`. Local `source/loader.c`
implements newline-separated `bzImage=...` and `initrd.img=...` mappings;
`cmdline.txt`/`vram.txt` use a different non-overriding reader. The examined
source and the user's ELF have not been proven to be the exact same build.

References:
- [PS5 warm-reboot limitations](https://wiki.ps5-linux.eu/post-install/warm-reboot-bazzite-deck/): a new kernel requires a cold start; warm-start hardware state caused hangs in testing.
- [Bazzite loader contract](https://github.com/VivaLaVent/ps5-bazzite-deck/blob/main/bootc/docs/loader-contract.md): stock path overrides only kernel/initrd, not command line/VRAM.
- [U-Boot A/B logic](https://github.com/u-boot/u-boot/blob/master/boot/android_ab.c): priority, successful_boot, tries, pre-boot attempt accounting.

## Experimental kexec A/B boot path (not recommended for flashing)

The PS5 loader remains unchanged. It reads fixed `bzImage`, `initrd.img`,
`cmdline.txt` and `vram.txt` files from the FAT partition named `boot`.
These files now form a bootstrap, analogous to a bootloader, not an Android slot.
The bootstrap kernel and its firmware stay fixed across an OTA.

`device/sony/prospero/boot` implements the bootstrap's static PID 1. It finds the
boot disk using `androidboot.boot_part_uuid`, reads AOSP `bootloader_control`
metadata at `misc + 2048`, chooses the highest-priority bootable slot, loads its
standard Android boot image with `kexec_file_load`, records the boot attempt,
and enters the selected kernel with `androidboot.slot_suffix=_a` or `_b`.
Both the kernel and the complete Android ramdisk are slot-specific and updated
by OTA. Merely selecting a ramdisk with a permanently shared Android kernel
would leave kernel updates and rollback incomplete; it is not used here.

The bootstrap uses the same kernel configuration as Android. It requires
`CONFIG_DEVTMPFS`, `CONFIG_KEXEC_FILE`, the x86 bzImage file loader and built-in
USB storage support. The kernel already preserves `hardware_subarch` and
`screen_info` across kexec. The CMA null-area fix in patch 0016 is required for
kexec's normal memory-placement fallback. No loader/exploit modification is
required, and the Android reboot path remains PS5 OS followed by manually
running the existing loader again.

### Storage and OTA

GPT names and factory sizes:

| Partition | Size | Purpose |
| --- | --- | --- |
| boot | 512 MiB | FAT bootstrap, not an OTA payload partition |
| boot_a, boot_b | 128 MiB each | Raw Android boot images |
| misc | 4 MiB | BCB, boot-control and Virtual A/B merge metadata |
| metadata | 64 MiB | Android metadata and snapshot state |
| super | 10752 MiB | Dynamic system, system_ext, product and vendor slots |
| userdata | Remaining space | FBE data and snapshot backing files |

Android boot header v1 keeps kernel and ramdisk in one standard payload image.
Header v2 requires a DTB, which this x86 platform does not have; v3/v4 would add
a vendor-boot split with no present hardware need. No fake DTB or FAT image
writer is used. The reference `com.android.hardware.boot` AIDL HAL uses the
same misc metadata as the bootstrap, without a custom HAL. Standard
`update_engine`, `update_verifier`, dynamic partitions and compressed userspace
Virtual A/B (`snapuserd`, lz4) handle the update. The reference optional
`otapreopt_script` system postinstall notifies ART of the staged slot, as on
Cuttlefish (with ext4 instead of erofs). No device-specific FAT postinstall
script is used: update_engine writes the inactive raw boot partition itself.

A factory `super.img` populates **only slot A**. The installer writes `boot.img`
to both raw boot partitions but marks B unbootable: B has no system yet. Do not
activate B with `bootctl` after a factory install. Install a full OTA to create
B's dynamic partitions/snapshots and switch slots normally. Do not switch
manually during snapshot creation/merge or assume old slots remain usable
after merge. The bootstrap refuses fallback away from the slot recorded in an
in-progress merge. Invalid CRC/version metadata causes an explicit stop, not a
silent metadata reset. Trial boots consume attempts; subsequent loader runs
can select the previous bootable slot before merge.

The bootstrap is not AVB-verified, as on the previous non-A/B path. There is no
new claim of verified boot, authenticated boot-control data or rollback-index
protection. Production acceptance requires maintainer review, PS5 kexec/device
reinitialization tests, boot-control VTS and repeated real OTA/merge/rollback
and power-interruption tests. The bootstrap itself needs a separate maintenance
procedure, like a bootloader; it is intentionally not modified by a normal OTA.

### Build and assemble

Inside a login shell in tmux on the build host:

```sh
source build/envsetup.sh
lunch lineage_prospero-cp2a-userdebug
m prospero_boot_dispatcher prospero_boot_metadata_test
out/host/linux-x86/nativetest64/prospero_boot_metadata_test/prospero_boot_metadata_test
m
m superimage
# OTA package generation still needs the no-recovery build gating resolved.
# The current m otapackage target is not exported; no OTA zip was produced.
```

The static dispatcher is staged under
`$OUT/recovery/root/system/bin/prospero_boot_dispatcher` to keep it out of the
Android images. It is not a recovery implementation. Assemble regular files
with `scripts/assemble-ab.py`, giving it `--product-out`, `--dispatcher`,
`--reference-bootfiles` (for the existing display/VRAM settings), and a new
`--output` directory. It emits a reproducible gzip/newc bootstrap initrd,
`boot.img`, sparse `super.img`, initial boot-control bytes and checksums.

`scripts/prepare-ab-disk.sh` and `scripts/install-ab-disk.sh` are **destructive
fresh-install tools** with USB/model/size/mount guards and typed confirmation.
Review them and back up data before running them yourself. Converting the
previous five-partition layout using these scripts **erases all Android data**.
The installer fills the FAT command line's `@BOOT_PARTUUID@` placeholder after
partitioning. The existing non-A/B scripts are not A/B installers.

Recovery/factory reset is not implemented in this bootstrap. A `boot-recovery`
BCB request stops visibly without clearing the request or erasing anything.
Do not invoke factory reset/reboot recovery during the initial A/B tests.

## Previous non-A/B images

Existing non-A/B images remain usable with their original layout and scripts:
`boot` (FAT), `misc`, `metadata`, `super`, `userdata`. Their `bzImage` is
`$OUT/kernel`, and `initrd.img` is `$OUT/ramdisk.img` from a non-A/B build.
The current A/B product replaces that build configuration; its factory super
image and slot-selecting fstab must not be mixed with an old single-slot image.
Keep the previous image set for restoration, which requires its original
layout and a fresh installation as well.
