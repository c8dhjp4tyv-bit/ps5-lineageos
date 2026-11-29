#!/bin/bash
# Usage: set KERNEL, INITRD and QEMU_DIR, then run run.sh [seconds].
set -euo pipefail
Q=${QEMU_DIR:?Pass the test directory produced by refresh.sh}
: "${KERNEL:?Set the PS5 test kernel path}" "${INITRD:?Set the PS5 initramfs path}"
[[ -f $Q/disk.img && -f $KERNEL && -f $INITRD ]]
APPEND="root=/dev/ram0 rw rdinit=/init console=ttyS0,115200 console=tty0 mitigations=off androidboot.hardware=ps5 androidboot.selinux=permissive androidboot.console=ttyS0 panic=0 printk.devkmsg=on loglevel=8 ignore_loglevel printk.time=1 ${EXTRA:-}"
timeout "${1:-90}" qemu-system-x86_64 -enable-kvm -cpu host -machine q35 -m 6G -smp 4 \
  -kernel "$KERNEL" -initrd "$INITRD" -append "$APPEND" \
  -drive "file=$Q/disk.img,format=raw,if=none,id=d0" -device qemu-xhci -device usb-storage,drive=d0 \
  -vga std -display none -monitor none -serial "file:$Q/serial.log" -no-reboot
