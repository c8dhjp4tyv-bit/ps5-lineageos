#!/bin/bash
# Factory reset of the PS5 Linux disk: rewrites the whole disk from ps5-ubuntu2604.img.xz,
# then installs the 6.18.65 kernel (with the fixed mts driver) as the default boot.
# Run with: sudo bash ~/ps5/reset-disk.sh
set -euo pipefail
DEV=${1:-/dev/sda}
IMG=/home/umutcagand/ps5/ps5-ubuntu2604.img.xz
BK=/home/umutcagand/ps5/disk-backup-$(date +%Y%m%d-%H%M)
R=/mnt/ps5root

id="$(lsblk -dno MODEL,SERIAL "$DEV" | xargs)"
[ "$id" = "TOSHIBA MQ04ABF100 881EPWN4T" ] || { echo "wrong disk: $id"; exit 1; }
[ -f "$IMG" ] || { echo "image missing"; exit 1; }

echo "About to ERASE all of $DEV ($id) and write the factory image."
read -r -p "Type YES to continue: " a; [ "$a" = YES ] || exit 1

mkdir -p $R

# 2. write the image
umount ${DEV}1 ${DEV}2 2>/dev/null || true
xz -dc "$IMG" | dd of="$DEV" bs=1M iflag=fullblock oflag=direct status=progress
sync
partprobe "$DEV"; sleep 2
udevadm settle

# 3. install 6.18 on top of the fresh image
[ "$(blkid -s LABEL -o value ${DEV}1)" = ubuntu2604 ] || { echo "sda1 label mismatch after write"; exit 1; }
bash /home/umutcagand/ps5/install-618.sh

# 4. make 6.18 the default boot, mts enabled, debug journal
mount ${DEV}1 $R
mount ${DEV}2 $R/boot/efi
B=$R/boot/efi
[ -f $B/bzImage ] && cp $B/bzImage $B/bzImage-7.3.3
[ -f $B/initrd.img ] && cp $B/initrd.img $B/initrd-7.3.3.img
cp $B/bzImage-6.18 $B/bzImage
cp $B/initrd-6.18.img $B/initrd.img
cat > $B/cmdline.txt <<'EOF'
root=LABEL=ubuntu2604 rw rootwait console=ttyTitania0 console=tty0 video=DP-1:1920x1080@60 mitigations=off idle=halt preempt=full debug ignore_loglevel loglevel=8 log_buf_len=16M printk.time=1
EOF
mkdir -p $R/etc/systemd/journald.conf.d
printf '[Journal]\nStorage=persistent\nSyncIntervalSec=1s\nRateLimitBurst=0\n' > $R/etc/systemd/journald.conf.d/ps5-debug.conf
mkdir -p $R/var/log/journal
ln -sf /dev/null $R/etc/systemd/system/wpa_supplicant.service
sync
umount -l $R/boot/efi; umount -l $R
echo "DONE. Disk is back to factory + 6.18.65. Take it to the PS5."
