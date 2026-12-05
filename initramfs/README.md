# PS5 Android initrd

The loader boots `bzImage` and `initrd.img` from the first FAT partition of the USB disk with the
command line in `cmdline.txt`. The initrd is the Android ramdisk plus the first stage fstab and the
GPU firmware that the built-in amdgpu driver needs before `/vendor` is mounted; see `build-initrd.sh`.

Disk layout (GPT partition names):
- `boot`: FAT, loader files (`bzImage`, `initrd.img`, `cmdline.txt`, `vram.txt`)
- `misc`: bootloader control block
- `metadata`: formatted by Android
- `super`: dynamic partitions `system`, `system_ext`, `product`, `vendor`
- `userdata`: formatted by Android

Android finds these partitions through `/dev/block/by-name`. Pass the PARTUUID of the `boot`
partition as `androidboot.boot_part_uuid`, so only the disk the console booted from is used even when
another disk is connected:

    root=/dev/ram0 rw rdinit=/init console=tty0 idle=halt preempt=full androidboot.hardware=ps5
    androidboot.selinux=enforcing firmware_class.path=/vendor/firmware
    androidboot.boot_part_uuid=<PARTUUID of boot>
