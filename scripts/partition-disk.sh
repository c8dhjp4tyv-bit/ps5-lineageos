#!/bin/bash
# Shrinks the Ubuntu root on the PS5 disk to 64 GiB and adds a ps5android partition
# (ext4, LABEL=ps5android) in the rest of the disk. Run: sudo bash ~/ps5/partition-disk.sh
set -euo pipefail
DEV=
for d in /dev/sd?; do
    sn=$(udevadm info -q property -n "$d" | sed -n 's/^ID_SERIAL_SHORT=//p')
    [ "$sn" = 881EPWN4T ] && DEV=$d
done
[ -n "$DEV" ] || { echo "PS5 disk (TOSHIBA 881EPWN4T) not found"; exit 1; }
[ "$(blkid -s LABEL -o value ${DEV}1)" = ubuntu2604 ] || { echo "${DEV}1 is not ubuntu2604"; exit 1; }
[ "$(blkid -s LABEL -o value ${DEV}2)" = boot ] || { echo "${DEV}2 is not boot"; exit 1; }
[ ! -e ${DEV}3 ] || { echo "${DEV}3 already exists, not touching"; exit 1; }
USED=$(lsblk -bno FSUSED ${DEV}1 2>/dev/null | head -1 || true)
echo "disk: $DEV"

umount ${DEV}1 ${DEV}2 2>/dev/null || true
e2fsck -f -y ${DEV}1 || [ $? -le 1 ]
resize2fs ${DEV}1 64G
echo Yes | parted $DEV ---pretend-input-tty resizepart 1 66GiB
parted -s $DEV mkpart ps5android ext4 66GiB 100%
partprobe $DEV; sleep 2; udevadm settle
mkfs.ext4 -F -L ps5android ${DEV}3
mkdir -p /mnt/ps5android
mount ${DEV}3 /mnt/ps5android
mkdir -p /mnt/ps5android/images /mnt/ps5android/data
chown -R "${SUDO_USER:-umutcagand}":"${SUDO_USER:-umutcagand}" /mnt/ps5android
umount /mnt/ps5android
e2fsck -f -n ${DEV}1 | tail -2
lsblk -o NAME,SIZE,FSTYPE,LABEL $DEV
echo "DONE: ${DEV}3 = ps5android (images/, data/)"
