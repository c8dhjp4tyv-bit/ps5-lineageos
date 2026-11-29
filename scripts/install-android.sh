#!/usr/bin/env bash
# Update an existing Android partition. No boot or userdata writes.
set -euo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/disk-common.sh"
[[ $# == 2 || ( $# == 3 && $3 == --apply ) ]] ||
    ps5_die 'Usage: install-android.sh <USB disk by-id> <raw image directory> [--apply]'
ps5_select_disk "$1"
part=$(ps5_partition ps5android ext4)
images=(system vendor product system_ext)
for name in "${images[@]}"; do
    src=$2/$name.img
    [[ -s $src && -f $src ]] || ps5_die "Missing image: $src"
    [[ $(blkid -p -s TYPE -o value -- "$src") == ext4 ]] || ps5_die "Not a raw ext4 image: $src"
done
printf 'Update the four Android images on %s (%s). Preserve metadata, userdata and boot files.\n' "$PS5_DISK" "$part"
[[ ${3:-} == --apply ]] || { printf 'Preview only. Nothing mounted or written.\n'; exit 0; }
ps5_mount "$part"
current=$PS5_ROOT/images
[[ -d $current && ! -L $current ]] || ps5_die 'Existing images directory required.'
for name in metadata "${images[@]}"; do
    [[ -f $current/$name.img && ! -L $current/$name.img ]] || ps5_die "Invalid installed image: $name.img"
done
if [[ -n $(find "$current" -mindepth 1 -maxdepth 1 ! -name metadata.img ! -name system.img ! -name vendor.img ! -name product.img ! -name system_ext.img -print -quit) ]]; then
    ps5_die 'Unexpected entries in images/; refusing to replace the directory.'
fi
stage=$(mktemp -d "$PS5_ROOT/.images-previous.XXXXXX")
chmod --reference="$current" "$stage"
ln "$current/metadata.img" "$stage/metadata.img"
for name in "${images[@]}"; do
    cp --sparse=always -- "$2/$name.img" "$stage/$name.img"
    cmp -- "$2/$name.img" "$stage/$name.img"
done
sync -f "$stage"
mv --exchange --no-copy -T "$stage" "$current"
sync -f "$current"
printf 'Previous images retained as %s.\n' "${stage##*/}"
ps5_unmount
