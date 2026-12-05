#!/bin/bash
# usage: build-initrd.sh <aosp ramdisk.img> <vendor-firmware-dir> <out initrd.img>
# initrd = AOSP ramdisk (gzip cpio) + overlay cpio (first stage fstab and the GPU firmware the
# built-in amdgpu driver loads before /vendor is mounted). Later archives override earlier ones.
set -euo pipefail
RD=${1:?ramdisk.img}; FW=${2:?firmware dir (vendor/sony/prospero/proprietary/vendor/firmware)}; OUT=${3:?out}
HERE=$(cd "$(dirname "$0")" && pwd)
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
mkdir "$W/ov"

cd "$W/ov"
mkdir -p lib/firmware/amdgpu
cp "$HERE/fstab.first_stage" fstab.ps5
cp "$FW"/amdgpu/cyan_skillfish2_*.bin lib/firmware/amdgpu/
find . | cpio -o -H newc --quiet | gzip -9 > "$W/overlay.cpio.gz"

cat "$RD" "$W/overlay.cpio.gz" > "$OUT"
ls -la "$OUT"
