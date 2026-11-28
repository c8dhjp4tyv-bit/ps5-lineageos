#!/bin/bash
# usage: switch-boot.sh android|ubuntu   (PS5 disk attached to this PC)
set -euo pipefail
which=${1:?android|ubuntu}
dev=$(for d in /dev/sd?; do [ "$(udevadm info -q property -n $d | sed -n 's/^ID_SERIAL_SHORT=//p')" = 881EPWN4T ] && echo $d; done)
[ -n "$dev" ] || { echo "PS5 disk not found"; exit 1; }
udisksctl mount -b ${dev}2 >/dev/null 2>&1 || true
B=$(lsblk -nro MOUNTPOINT ${dev}2)
[ -n "$B" ] || { echo "boot partition not mounted"; exit 1; }
case $which in
  android) k=bzImage-android-v5; i=initrd-android.img; c=cmdline-android.txt ;;
  ubuntu)  k=bzImage-android-v2; i=initrd-ubuntu.img;  c=cmdline-ubuntu.txt ;;
  *) echo "android|ubuntu"; exit 1 ;;
esac
cp "$B/$k" "$B/bzImage" && cp "$B/$i" "$B/initrd.img" && cp "$B/$c" "$B/cmdline.txt" && sync
echo "boot -> $which ($k, $i, $c)"; ls -la "$B/bzImage" "$B/initrd.img" "$B/cmdline.txt" | awk '{print $5,$9}'
