#!/bin/bash
# usage: build-initrd.sh <aosp ramdisk.img> <vendor-firmware-dir> <out initrd.img>
# initrd = AOSP ramdisk (gzip cpio) + overlay cpio (stage0 as /init, AOSP init as /init.android,
# busybox, fstab, GPU firmware, mount points). Later archives override earlier ones.
set -euo pipefail
RD=${1:?ramdisk.img}; FW=${2:?firmware dir (vendor/sony/prospero/proprietary/vendor/firmware)}; OUT=${3:?out}
HERE=$(cd "$(dirname "$0")" && pwd)
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
mkdir "$W/ov" "$W/rd"

# the real first-stage init out of the AOSP ramdisk (regular file only)
( cd "$W/rd" && gzip -dc "$RD" | cpio -idm --quiet init )
[ -f "$W/rd/init" ] && [ ! -L "$W/rd/init" ] || { echo "init not found in ramdisk"; exit 1; }

cd "$W/ov"
cp "$W/rd/init" init.android
cp "$HERE/stage0/init" init
mkdir -p bin lib/firmware/amdgpu lib/nxp system vendor product system_ext data mnt/disk proc sys dev
cp "$HERE/stage0/bin/busybox" bin/busybox
for a in sh mount umount mkdir sleep findfs losetup date dd cat ls sync; do ln -sf busybox bin/$a; done
cp "$HERE/fstab.first_stage" fstab.ps5
cp "$FW"/amdgpu/cyan_skillfish2_*.bin lib/firmware/amdgpu/
cp "$FW"/nxp/*.bin lib/nxp/ 2>/dev/null || true
find . | cpio -o -H newc --quiet | gzip -9 > "$W/overlay.cpio.gz"

cat "$RD" "$W/overlay.cpio.gz" > "$OUT"
ls -la "$OUT"
