#!/usr/bin/env bash
# Select an already installed boot profile without changing partition layout.
set -euo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/disk-common.sh"
[[ $# == 2 || ( $# == 3 && $3 == --apply ) ]] ||
    ps5_die 'Usage: switch-boot.sh <USB disk by-id> <android|ubuntu> [--apply]'
case $2 in
    android) sources=(bzImage-android-v5 initrd-android.img cmdline-android.txt) ;;
    ubuntu)  sources=(bzImage-android-v2 initrd-ubuntu.img cmdline-ubuntu.txt) ;;
    *) ps5_die 'Expected android or ubuntu.' ;;
esac
ps5_select_disk "$1"
part=$(ps5_partition boot vfat)
printf 'Select the %s boot profile on %s (%s).\n' "$2" "$PS5_DISK" "$part"
[[ ${3:-} == --apply ]] || { printf 'Preview only. Nothing mounted or written.\n'; exit 0; }
ps5_mount "$part"
active=(bzImage initrd.img cmdline.txt)
for file in "${sources[@]}" "${active[@]}"; do
    [[ -s $PS5_ROOT/$file && -f $PS5_ROOT/$file && ! -L $PS5_ROOT/$file ]] || ps5_die "Missing or invalid boot file: $file"
done
backup=$(mktemp -d "$PS5_ROOT/.boot-previous.XXXXXX")
mkdir "$backup/next"
for i in "${!active[@]}"; do
    cp -- "$PS5_ROOT/${active[i]}" "$backup/${active[i]}"
    cp -- "$PS5_ROOT/${sources[i]}" "$backup/next/${active[i]}"
    cmp -- "$PS5_ROOT/${sources[i]}" "$backup/next/${active[i]}"
done
sync -f "$backup"
for file in "${active[@]}"; do mv -T -- "$backup/next/$file" "$PS5_ROOT/$file"; done
sync -f "$PS5_ROOT"
printf 'Previous boot files retained as %s.\n' "${backup##*/}"
ps5_unmount
