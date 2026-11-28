# PS5 Android initramfs (stage0)

Disk layout (USB disk, free space after the Ubuntu partitions):
- sda3  ext4, LABEL=ps5android: images/{system,vendor,product,system_ext}.img, data/ (userdata)

cmdline for bring-up:
  root=/dev/ram0 rw console=tty0 androidboot.hardware=ps5 androidboot.selinux=permissive
  androidboot.console=tty0 video=DP-1:1920x1080@60 mitigations=off

Untested: Android first-stage init may want an fstab (fstab.ps5) or may FATAL on missing early mounts;
expect to iterate on this over SSH-less boots (journal is not available: use pstore/serial or the
fbcon log). Keep Ubuntu on sda1/sda2 for rescue and for reading logs.
