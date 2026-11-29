# PS5 Android initramfs (stage0)

Disk layout (USB disk, free space after the Ubuntu partitions):
- sda3  ext4, LABEL=ps5android: images/{system,vendor,product,system_ext}.img, data/ (userdata)

cmdline for bring-up:
  root=/dev/ram0 rw console=tty0 androidboot.hardware=ps5 androidboot.selinux=permissive
  androidboot.console=tty0 video=DP-1:1920x1080@60 mitigations=off

Keep `androidboot.hardware=ps5` for the `lineage_prospero` product. Stage0 sets up the loop devices, and Android first-stage init reads `fstab.ps5` from the ramdisk.

Keep Ubuntu on sda1/sda2 for rescue and reading logs.
