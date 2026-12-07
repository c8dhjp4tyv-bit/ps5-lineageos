#!/usr/bin/env bash
# Patch an explicit offline raw vendor image; the original is kept for rollback.
set -Eeuo pipefail
[[ $# == 1 && -f $1 && ! -L $1 ]] || { printf 'Usage: patch-vendor-rc.sh <raw vendor.img>\n' >&2; exit 1; }
img=$(realpath -e -- "$1")
[[ $(blkid -p -s TYPE -o value -- "$img") == ext4 ]] || { printf 'Expected a raw ext4 image.\n' >&2; exit 1; }
repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
dev=${PS5_DEVICE_TREE:-$repo/../android_device_sony_prospero}
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
# Stage beside the target so the final exchange cannot cross filesystems.
backup=$(mktemp "$(dirname -- "$img")/.vendor-before-rc.XXXXXX.img")
cp --sparse=always --preserve=mode -- "$img" "$backup"
for pair in 'init.ps5.rc:/etc/init/hw/init.ps5.rc' 'ps5-tv-features.xml:/etc/permissions/ps5-tv-features.xml'; do
    src=${pair%%:*}
    inner=${pair#*:}
    cp -- "$dev/$src" "$work/$src"
    debugfs -R "ea_get -f \"$work/$src.label\" $inner security.selinux" "$backup" 2>/dev/null
    [[ -s $work/$src.label ]]
    debugfs -w -R "rm $inner" "$backup" >/dev/null
    debugfs -w -R "write \"$work/$src\" $inner" "$backup" >/dev/null
    debugfs -w -R "set_inode_field $inner uid 0" "$backup" >/dev/null
    debugfs -w -R "set_inode_field $inner gid 0" "$backup" >/dev/null
    debugfs -w -R "set_inode_field $inner mode 0100644" "$backup" >/dev/null
    debugfs -w -R "ea_set -f \"$work/$src.label\" $inner security.selinux" "$backup" >/dev/null
    debugfs -R "dump $inner \"$work/$src.after\"" "$backup" 2>/dev/null
    debugfs -R "ea_get -f \"$work/$src.label.after\" $inner security.selinux" "$backup" 2>/dev/null
    cmp -- "$work/$src" "$work/$src.after"
    cmp -- "$work/$src.label" "$work/$src.label.after"
done
e2fsck -fn "$backup" >/dev/null
sync -f "$backup"
mv --exchange --no-copy -T "$backup" "$img"
sync -f "$img"
printf 'Patched %s (original: %s)\n' "$img" "$backup"
