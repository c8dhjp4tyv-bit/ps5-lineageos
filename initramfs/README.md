# PS5 boot files

The loader boots `bzImage`, `initrd.img` and `cmdline.txt` from the first FAT partition of the USB
disk. Take them from the build: `bzImage` is `$OUT/kernel` and `initrd.img` is `$OUT/ramdisk.img`,
which carries the first stage fstab and the firmware that built-in drivers need before `/vendor` is
mounted (GPU, VCN, Bluetooth, wireless regulatory database).

Disk layout (GPT partition names):
- `boot`: FAT, loader files (`bzImage`, `initrd.img`, `cmdline.txt`, `vram.txt`)
- `misc`: bootloader control block
- `metadata`: formatted by Android
- `super`: dynamic partitions `system`, `system_ext`, `product`, `vendor` (`$OUT/super.img`)
- `userdata`: formatted by Android

Android finds these partitions through `/dev/block/by-name`. Pass the PARTUUID of the `boot`
partition as `androidboot.boot_part_uuid`, so only the disk the console booted from is used even when
another disk is connected:

    root=/dev/ram0 rw rdinit=/init console=tty0 idle=halt preempt=full androidboot.hardware=ps5
    androidboot.selinux=enforcing firmware_class.path=/vendor/firmware
    androidboot.boot_part_uuid=<PARTUUID of boot>
