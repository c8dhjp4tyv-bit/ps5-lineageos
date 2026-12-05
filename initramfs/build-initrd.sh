#!/bin/bash
# usage: build-initrd.sh <aosp ramdisk.img> <vendor-firmware-dir> <wireless-regdb-dir> <out initrd.img>
# initrd = AOSP ramdisk (gzip cpio) + overlay cpio (first stage fstab and the firmware the built-in
# drivers load before /vendor is mounted: GPU and VCN, wireless regulatory database). Later archives
# override earlier ones.
set -euo pipefail
RD=${1:?ramdisk.img}; FW=${2:?firmware dir (vendor/sony/prospero/proprietary/vendor/firmware)}
REGDB=${3:?external/wireless-regdb}; OUT=${4:?out}
HERE=$(cd "$(dirname "$0")" && pwd)
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
mkdir "$W/ov"

cd "$W/ov"
mkdir -p lib/firmware/amdgpu
cp "$HERE/fstab.first_stage" fstab.ps5
cp "$FW"/amdgpu/cyan_skillfish2_*.bin "$FW"/amdgpu/ps5_vcn.bin lib/firmware/amdgpu/
cp "$REGDB"/regulatory.db "$REGDB"/regulatory.db.p7s lib/firmware/
find . | cpio -o -H newc --quiet | gzip -9 > "$W/overlay.cpio.gz"

cat "$RD" "$W/overlay.cpio.gz" > "$OUT"
ls -la "$OUT"
