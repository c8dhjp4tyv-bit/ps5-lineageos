# PS5 boot files

The PS5 Linux loader runs on PS5 OS and boots Linux on rest-mode resume. It
reads its files from the FAT `boot` partition of the USB disk.

## A/B boot

Android uses standard A/B updates. The loader selects the slot itself, before
any kernel runs, so a broken kernel still falls back to the other slot.

This needs a loader with the opt-in Android A/B boot path (`android-ab.cfg`).
Without that file the loader keeps booting `bzImage` and `initrd.img` from FAT,
so other distributions are unaffected. With it, the loader:

- finds the disk behind the FAT mount and checks its GPT,
- reads the standard `bootloader_control` metadata at `misc` + 2048,
- picks the highest priority bootable slot; an unverified slot spends one try
  per boot, and a slot without tries is skipped,
- never leaves the slot of an in-progress Virtual A/B merge,
- saves the decremented tries to `misc` (flushed and read back) before booting,
- loads kernel and ramdisk from the slot's `boot_a` or `boot_b` Android boot
  image (header v1), marking an invalid image unbootable,
- appends the image's command line and `androidboot.slot_suffix` to
  `cmdline.txt`.

A successful slot boots without writing to the disk. Rollback needs the loader
to run again: a kernel that hangs stays hung until the console is power cycled.

FAT `boot` partition contents:

| File | Purpose |
| --- | --- |
| `android-ab.cfg` | Enables the A/B path (empty) |
| `cmdline.txt` | Loader-side arguments, including `androidboot.boot_part_uuid` |
| `vram.txt` | VRAM size |
| `lib/` | Firmware dumped by the loader |

### Storage and OTA

| Partition | Size | Purpose |
| --- | --- | --- |
| boot | 512 MiB | FAT, loader files only |
| boot_a, boot_b | 128 MiB each | Android boot images (kernel + ramdisk) |
| misc | 4 MiB | Bootloader message, boot control, Virtual A/B merge state |
| metadata | 64 MiB | Android metadata and snapshot state |
| super | 10752 MiB | Dynamic system, system_ext, product and vendor |
| userdata | Remaining space | FBE data and snapshot backing files |

Boot header v1 keeps kernel and ramdisk in one image; v2 requires a DTB, which
x86 does not have. The reference `com.android.hardware.boot` AIDL HAL,
`update_engine`, `update_verifier` and compressed Virtual A/B (`snapuserd`,
lz4) are used unchanged, as on Cuttlefish.

A factory `super.img` only populates slot A. The installer writes `boot.img`
to both boot partitions and marks B unbootable until an OTA creates its
dynamic partitions. Do not activate B with `bootctl` after a factory install.

There is no verified boot: the loader does not check signatures, as before.

### Build and install

```sh
m && m superimage
scripts/assemble-ab.py --product-out $OUT --reference-bootfiles <old bootfiles> --output <dir>
sudo bash scripts/prepare-ab-disk.sh /dev/sdX '<model>' <min-bytes> <max-bytes>   # erases the disk
sudo bash scripts/install-ab-disk.sh /dev/sdX '<model>' <min-bytes> <max-bytes> <dir>
```

`prepare-ab-disk.sh` creates a fresh layout and erases all data on the disk.

## Previous non-A/B images

Non-A/B images use `boot` (FAT with `bzImage`, `initrd.img`), `misc`,
`metadata`, `super` and `userdata`, and the `prepare-ps5-disk.sh` /
`install-ps5-disk.sh` scripts. They cannot be mixed with the A/B layout.
