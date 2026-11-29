#!/usr/bin/env bash
# Build a new QEMU disk from local Android sparse or raw ext4 images.
set -euo pipefail
[[ $# == 2 ]] || { printf 'Usage: refresh.sh <image directory> <new QEMU directory>\n' >&2; exit 1; }
input=$(realpath -e -- "$1")
output=$(realpath -m -- "$2")
mkdir -- "$output"
mkdir -p -- "$output/root/images"
for part in system vendor product system_ext; do
    src=$input/$part.img
    dst=$output/root/images/$part.img
    [[ -f $src && -s $src ]]
    if [[ $(blkid -p -s TYPE -o value -- "$src" || :) == ext4 ]]; then
        cp --sparse=always -- "$src" "$dst"
    else
        simg2img "$src" "$dst"
    fi
    [[ $(blkid -p -s TYPE -o value -- "$dst") == ext4 ]]
done
mkfs.ext4 -q -F -L metadata "$output/root/images/metadata.img" 64M
truncate -s 16G "$output/disk.img"
parted -s "$output/disk.img" mklabel gpt mkpart p1 1MiB 2MiB mkpart p2 2MiB 3MiB mkpart ps5android ext4 3MiB 100%
mkfs.ext4 -q -F -L ps5android -E offset=$((3*1024*1024)) -d "$output/root" "$output/disk.img" $((16*1024*1024 - 4*1024))k
printf 'QEMU disk ready: %s\n' "$output/disk.img"
