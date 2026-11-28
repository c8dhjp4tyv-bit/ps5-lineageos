#!/bin/bash
# Writes the latest Android images, kernel, initrd and cmdline to the PS5 disk (attached to this PC).
# usage: install-android.sh   (no sudo needed: uses udisksctl)
set -euo pipefail
Q=$HOME/ps5/android/qemu; O=$HOME/ps5/android/out; T=$HOME/ps5/android/test
dev=$(for d in /dev/sd?; do [ "$(udevadm info -q property -n $d | sed -n 's/^ID_SERIAL_SHORT=//p')" = 881EPWN4T ] && echo $d; done)
[ -n "$dev" ] || { echo "PS5 disk (881EPWN4T) not attached"; exit 1; }
udisksctl mount -b ${dev}3 >/dev/null 2>&1 || true
udisksctl mount -b ${dev}2 >/dev/null 2>&1 || true
P=$(lsblk -nro MOUNTPOINT ${dev}3); B=$(lsblk -nro MOUNTPOINT ${dev}2)
[ -n "$P" ] && [ -n "$B" ] || { echo "mount failed"; exit 1; }
mkdir -p $P/images
for f in system vendor product system_ext metadata; do cp --sparse=always $Q/root/images/$f.img $P/images/$f.img; done
cp $T/bzImage-android-v5 $B/bzImage-android-v5
cp $O/initrd-android.img $B/initrd-android.img
cat > $B/cmdline-android.txt <<'EOC'
root=/dev/ram0 rw rdinit=/init console=tty0 video=DP-1:1920x1080@60 mitigations=off idle=halt preempt=full androidboot.hardware=ps5 androidboot.selinux=permissive androidboot.console=tty0 panic=0 printk.devkmsg=on loglevel=7 printk.time=1
EOC
cp $B/bzImage-android-v5 $B/bzImage; cp $B/initrd-android.img $B/initrd.img; cp $B/cmdline-android.txt $B/cmdline.txt
sed -i 's/k=bzImage-android-v4/k=bzImage-android-v5/' $HOME/ps5/switch-boot.sh
sync
udisksctl unmount -b ${dev}3 >/dev/null; udisksctl unmount -b ${dev}2 >/dev/null
echo "OK: Android installed. After boot: adb connect 10.42.0.240:5555 ; logs also in ps5android/ps5-logcat.txt"
