#!/bin/bash
# usage: run.sh [seconds]  - boots the PS5 Android kernel+initrd in QEMU, serial log in qemu/serial.log
Q=$(cd "$(dirname "$0")" && pwd)
KERNEL=${KERNEL:-$HOME/ps5/android/test/bzImage-android-v4}
INITRD=${INITRD:-$HOME/ps5/android/out/initrd-android.img}
APPEND="root=/dev/ram0 rw rdinit=/init console=ttyS0,115200 console=tty0 mitigations=off androidboot.hardware=ps5 androidboot.selinux=permissive androidboot.console=ttyS0 panic=0 printk.devkmsg=on loglevel=8 ignore_loglevel printk.time=1 ${EXTRA:-}"
timeout ${1:-90} qemu-system-x86_64 -enable-kvm -cpu host -machine q35 -m 6G -smp 4 \
  -kernel "$KERNEL" -initrd "$INITRD" -append "$APPEND" \
  -drive file=$Q/disk.img,format=raw,if=none,id=d0 -device qemu-xhci -device usb-storage,drive=d0 \
  -vga std -display none -monitor none -serial file:$Q/serial.log -no-reboot
