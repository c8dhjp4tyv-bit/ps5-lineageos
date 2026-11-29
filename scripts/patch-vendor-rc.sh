#!/usr/bin/env bash
# Replaces /etc/init/hw/init.ps5.rc inside the PS5 disk's vendor.img (raw ext4) with the local
# device/sony/prospero/init.ps5.rc, keeping the SELinux label. No server, no rebuild.
# usage: patch-vendor-rc.sh            (PS5 disk attached to this PC, no sudo needed)
#        patch-vendor-rc.sh <vendor.img>   (patch a copy for testing)
set -Eeuo pipefail
dev="$HOME/ps5/android/device/sony/prospero"
rc="$dev/init.ps5.rc"
inner=/etc/init/hw/init.ps5.rc
feat="$dev/ps5-tv-features.xml"
feat_inner=/etc/permissions/ps5-tv-features.xml
[[ -s "$rc" ]] && grep -q ps5_logcat_file "$rc"

mounted_here=
if [[ $# -ge 1 ]]; then
    img=$1
else
    mapfile -t disks < <(lsblk -dnpo PATH,SERIAL | awk '$2=="881EPWN4T" {print $1}')
    [[ ${#disks[@]} -eq 1 ]] || { echo "PS5 disk (881EPWN4T) is not attached" >&2; exit 1; }
    part=${disks[0]}3
    [[ $(lsblk -dnro LABEL "$part") == ps5android ]]
    if findmnt -n -S "$part" >/dev/null; then udisksctl unmount -b "$part"; fi
    udisksctl mount -b "$part"
    mounted_here=$part
    img=$(findmnt -n -o TARGET --source "$part")/images/vendor.img
fi
[[ -f "$img" && ! -L "$img" ]]

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"; [[ -n "$mounted_here" ]] && udisksctl unmount -b "$mounted_here" >/dev/null || true' EXIT

# keep the original label and make sure the file really is the one we expect
debugfs -R "dump $inner $tmp/old.rc" "$img" 2>/dev/null
[[ -s "$tmp/old.rc" ]] && grep -q 'ps5_logcat_file' "$tmp/old.rc"
debugfs -R "ea_get -f $tmp/label $inner security.selinux" "$img" 2>/dev/null
[[ -s "$tmp/label" ]]
cp --reflink=auto "$img" "$img.before-rc-patch"

debugfs -w -R "rm $inner" "$img" >/dev/null
debugfs -w -R "write $rc $inner" "$img" >/dev/null
debugfs -w -R "ea_set -f $tmp/label $inner security.selinux" "$img" >/dev/null

# same for the permissions file (features such as ethernet)
debugfs -R "ea_get -f $tmp/flabel $feat_inner security.selinux" "$img" 2>/dev/null
[[ -s "$tmp/flabel" ]]
debugfs -w -R "rm $feat_inner" "$img" >/dev/null
debugfs -w -R "write $feat $feat_inner" "$img" >/dev/null
debugfs -w -R "ea_set -f $tmp/flabel $feat_inner security.selinux" "$img" >/dev/null
debugfs -R "dump $feat_inner $tmp/new.xml" "$img" 2>/dev/null
cmp "$feat" "$tmp/new.xml"

# verify content and label
debugfs -R "dump $inner $tmp/new.rc" "$img" 2>/dev/null
cmp "$rc" "$tmp/new.rc"
debugfs -R "ea_get -f $tmp/label.after $inner security.selinux" "$img" 2>/dev/null
cmp "$tmp/label" "$tmp/label.after"
e2fsck -fn "$img" >/dev/null
sync
printf 'Patched %s (backup: %s)\n' "$img" "$img.before-rc-patch"
