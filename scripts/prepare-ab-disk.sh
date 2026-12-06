#!/usr/bin/env bash
# SPDX-FileCopyrightText: The LineageOS Project
# SPDX-License-Identifier: Apache-2.0
# DESTRUCTIVE: fresh A/B layout; never run on a disk containing data to preserve.
# Usage: sudo bash prepare-ab-disk.sh /dev/sdX 'TOSHIBA MQ04ABF100' min-bytes max-bytes
set -euo pipefail
source "$(dirname -- "$(readlink -f -- "$0")")/ab-disk-common.sh"
[[ ${ALLOW_EXPERIMENTAL_PS5_AB:-} == yes ]] || ab_die 'A/B boot design is not approved. Do not repartition; review the native-loader proposal first.'
for tool in lsblk blockdev sgdisk wipefs partprobe udevadm mkfs.vfat dd; do
    command -v "$tool" >/dev/null || ab_die "Missing $tool."
done
ab_disk "$@"
ab_confirm "ALL partitions and ALL Android data on $dev ($size bytes) WILL BE ERASED."
ab_disk "$@"
wipefs -a "$dev"
sgdisk --zap-all "$dev"
sgdisk -n 1:0:+512M -t 1:0700 -c 1:boot \
       -n 2:0:+128M -t 2:8300 -c 2:boot_a \
       -n 3:0:+128M -t 3:8300 -c 3:boot_b \
       -n 4:0:+4M -t 4:8300 -c 4:misc \
       -n 5:0:+64M -t 5:8300 -c 5:metadata \
       -n 6:0:+10752M -t 6:8300 -c 6:super \
       -n 7:0:0 -t 7:8300 -c 7:userdata "$dev"
partprobe "$dev"
udevadm settle
mkfs.vfat -F 32 -n PS5BOOT "$(ab_partition boot)"
for label in boot_a boot_b misc metadata super userdata; do
    part=$(ab_partition "$label")
    wipefs -a "$part"
    dd if=/dev/zero of="$part" bs=1M count=4 conv=fsync status=none
done
sync
sgdisk --verify "$dev"
lsblk -o NAME,SIZE,PARTLABEL,LABEL,FSTYPE "$dev"
printf 'Fresh A/B layout prepared. No Android installation yet.\n'
