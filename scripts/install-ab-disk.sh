#!/usr/bin/env bash
# SPDX-FileCopyrightText: The LineageOS Project
# SPDX-License-Identifier: Apache-2.0
# Fresh installation only. The factory super image is NOT an update for existing data.
# Usage: sudo bash install-ab-disk.sh /dev/sdX 'TOSHIBA MQ04ABF100' min-bytes max-bytes /path/to/ab1-test
set -euo pipefail
source "$(dirname -- "$(readlink -f -- "$0")")/ab-disk-common.sh"
[[ ${ALLOW_EXPERIMENTAL_PS5_AB:-} == yes ]] || ab_die 'A/B boot design is not approved. Do not install the kexec prototype; review the native-loader proposal first.'
[[ $# == 5 ]] || ab_die 'Expected disk, model, min-bytes, max-bytes, image directory.'
images=$(readlink -e -- "$5") || ab_die 'Image directory missing.'
for tool in lsblk blockdev blkid simg2img sha256sum cmp mount umount python3; do
    command -v "$tool" >/dev/null || ab_die "Missing $tool."
done
ab_disk "${@:1:4}"
(cd "$images" && sha256sum -c SHA256SUMS)
for label in boot boot_a boot_b misc metadata super userdata; do
    ab_partition "$label" >/dev/null
done
[[ $(blockdev --getsize64 "$(ab_partition boot_a)") == 134217728 && \
   $(blockdev --getsize64 "$(ab_partition boot_b)") == 134217728 && \
   $(blockdev --getsize64 "$(ab_partition super)") == 11274289152 ]] || ab_die 'Wrong partition sizes.'
python3 -I - "$images" "$(ab_partition metadata)" "$(ab_partition userdata)" <<'PY'
import struct
import sys
from pathlib import Path
p = Path(sys.argv[1])
h = (p / 'boot.img').read_bytes()
assert h[:8] == b'ANDROID!' and struct.unpack_from('<I', h, 40)[0] == 1
assert len(h) <= 134217728
assert (p / 'boot-control.bin').stat().st_size == 32
with (p / 'super.img').open('rb') as f:
    header = f.read(28)
magic, major, minor, file_size, chunk_size, block_size, blocks, chunks, checksum = struct.unpack('<IHHHHIIII', header)
assert magic == 0xed26ff3a and major == 1 and block_size * blocks == 11274289152
for device in sys.argv[2:]:
    with open(device, 'rb', buffering=0) as f:
        assert f.read(4096) == bytes(4096), 'Not a fresh layout: metadata/userdata are nonempty'
PY
ab_confirm "Fresh installation on $dev. Requires the destructive prepare-ab-disk.sh layout; existing data is NOT preserved."
ab_disk "${@:1:4}"
for label in boot_a boot_b; do
    part=$(ab_partition "$label")
    dd if="$images/boot.img" of="$part" bs=4M conv=fsync status=progress
    cmp -n "$(stat -c %s "$images/boot.img")" "$images/boot.img" "$part"
done
simg2img "$images/super.img" "$(ab_partition super)"
dd if="$images/boot-control.bin" of="$(ab_partition misc)" bs=1 seek=2048 conv=notrunc,fsync status=none
cmp -n 32 -i 0:2048 "$images/boot-control.bin" "$(ab_partition misc)"
uuid=$(blkid -s PARTUUID -o value "$(ab_partition boot)")
[[ $uuid =~ ^[a-fA-F0-9-]{36}$ ]] || ab_die 'Missing boot PARTUUID.'
mnt=$(mktemp -d)
mounted=false
cleanup() {
    if $mounted; then umount "$mnt" || return; fi
    rmdir "$mnt"
}
trap cleanup EXIT
mount -o nodev,nosuid,noexec "$(ab_partition boot)" "$mnt"
mounted=true
cp -r "$images/bootfiles/." "$mnt/"
python3 -I - "$mnt/cmdline.txt" "$uuid" <<'PY'
import sys
from pathlib import Path
p = Path(sys.argv[1])
s = p.read_text()
assert s.count('@BOOT_PARTUUID@') == 1
p.write_text(s.replace('@BOOT_PARTUUID@', sys.argv[2]))
PY
for file in bzImage initrd.img vram.txt; do
    cmp "$images/bootfiles/$file" "$mnt/$file"
done
sync
umount "$mnt"
mounted=false
printf 'Installed A/B factory image; slot A active, slot B intentionally unbootable until OTA.\n'
printf 'Boot PARTUUID: %s\n' "$uuid"
printf 'Do not use the old non-A/B installer or flash a factory super image as an OTA.\n'
