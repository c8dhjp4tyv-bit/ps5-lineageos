#!/usr/bin/env bash
# Shared guards for utilities that operate on a prepared external PS5 disk.

ps5_die() { printf 'Error: %s\n' "$*" >&2; exit 1; }

ps5_select_disk() {
    PS5_DISK_ID=$1
    [[ $PS5_DISK_ID == /dev/disk/by-id/usb-* && ${PS5_DISK_ID##*/} == "${PS5_DISK_ID#/dev/disk/by-id/}" && -L $PS5_DISK_ID ]] ||
        ps5_die 'Pass the existing /dev/disk/by-id/usb-* link for the whole disk.'
    PS5_DISK=$(readlink -e -- "$PS5_DISK_ID") || ps5_die 'Disk unavailable.'
    [[ -b $PS5_DISK && $(lsblk -dnro TYPE,TRAN -- "$PS5_DISK") == 'disk usb' ]] ||
        ps5_die 'The link must identify a whole USB disk, not a partition.'
    local inventory
    inventory=$(lsblk -nrpo TYPE,MOUNTPOINT -- "$PS5_DISK") || ps5_die 'Cannot inspect disk use.'
    if grep -qEv '^(disk|part) *$' <<< "$inventory"; then
        ps5_die 'Unmount the disk and deactivate swap, encryption, RAID or LVM before continuing.'
    fi
}

ps5_partition() {
    local label=$1 type=$2 parts
    parts=$(lsblk -nrpo PATH,TYPE,LABEL,FSTYPE -- "$PS5_DISK") || ps5_die 'Cannot inspect partitions.'
    local -a matches
    mapfile -t matches < <(awk -v label="$label" -v type="$type" '$2=="part" && $3==label && $4==type {print $1}' <<< "$parts")
    [[ ${#matches[@]} == 1 ]] || ps5_die "Expected exactly one $type partition labeled $label on the selected disk."
    printf '%s\n' "${matches[0]}"
}

ps5_mount() {
    local part=$1
    [[ $(readlink -e -- "$PS5_DISK_ID") == "$PS5_DISK" && -b $part ]] || ps5_die 'Disk identity changed.'
    if findmnt -n --source "$part" >/dev/null; then ps5_die 'The target partition is already mounted.'; fi
    udisksctl mount -b "$part" >/dev/null
    PS5_MOUNTED=$part
    trap 'if [[ -n ${PS5_MOUNTED:-} ]]; then udisksctl unmount -b "$PS5_MOUNTED" >/dev/null || printf "Unmount failed: %s\n" "$PS5_MOUNTED" >&2; fi' EXIT
    PS5_ROOT=$(findmnt -n -o TARGET --source "$part")
    [[ -d $PS5_ROOT ]] || ps5_die 'Cannot determine the mount directory.'
}

ps5_unmount() {
    udisksctl unmount -b "$PS5_MOUNTED" >/dev/null
    PS5_MOUNTED=
}
