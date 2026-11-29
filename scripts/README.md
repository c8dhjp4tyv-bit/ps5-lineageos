# Disk tools

These tools work with an already prepared external PS5 disk. They do not pick a disk by default. Shut down the console, back up the disk, and select its **whole-disk** `/dev/disk/by-id/usb-*` link after checking its model, capacity and partitions. The selected disk must be unmounted and unused. Run the scripts with Bash on Linux; image updates require GNU `mv` with `--exchange` support.

- `partition-disk.sh <USB disk by-id>` is a read-only preflight. It expects a FAT partition labeled `boot` and an ext4 Android data partition labeled `ps5android`. Create or recover the layout separately on a backed-up disk; this repository no longer automates shrinking or factory reset.
- `install-android.sh <USB disk by-id> <raw image directory>` previews an update to an existing Android installation. Add `--apply` to copy and verify `system.img`, `vendor.img`, `product.img`, and `system_ext.img` and switch the image set. Existing metadata, userdata, and boot files are preserved. The previous set remains on the disk for rollback. The input must be raw ext4, not Android sparse images or the emulator-only vendor image.
- `switch-boot.sh <USB disk by-id> <android|ubuntu>` previews a switch between existing boot profiles. Add `--apply` to copy the requested profile; the previous active boot files remain in a backup directory. It does not install a missing profile.
- `patch-vendor-rc.sh <raw vendor.img>` takes an explicit image file. Use it on a local offline copy, not an image in use by a console or VM. It checks the replacement and preserves the original.

For a QEMU test disk, run `qemu/refresh.sh <image directory> <new QEMU directory>` with local images. To boot it, supply `KERNEL`, `INITRD` and `QEMU_DIR` to `qemu/run.sh`.
