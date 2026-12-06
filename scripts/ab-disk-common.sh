#!/usr/bin/env bash
# SPDX-FileCopyrightText: The LineageOS Project
# SPDX-License-Identifier: Apache-2.0

ab_die() { printf 'Error: %s\n' "$*" >&2; exit 1; }

ab_disk() {
    [[ $EUID == 0 ]] || ab_die 'Run this script yourself with sudo.'
    [[ $# == 4 ]] || ab_die 'Expected whole-disk path, model, minimum bytes, maximum bytes.'
    dev=$(readlink -e -- "$1") || ab_die 'Disk path is unavailable.'
    expected=$2 min=$3 max=$4
    [[ $min =~ ^[0-9]+$ && $max =~ ^[0-9]+$ ]] || ab_die 'Invalid size bounds.'
    [[ -b $dev && $(lsblk -dnro TYPE "$dev") == disk ]] || ab_die 'Not a whole disk.'
    [[ $(lsblk -dnro TRAN "$dev") == usb ]] || ab_die 'Not a USB disk.'
    model=$(lsblk -dnro MODEL "$dev" | xargs)
    [[ $model == "$expected" ]] || ab_die "Model '$model' is not '$expected'."
    size=$(blockdev --getsize64 "$dev")
    (( size >= min && size <= max )) || ab_die "Size $size outside $min..$max."
    local inventory
    inventory=$(lsblk -nrpo TYPE,MOUNTPOINT "$dev")
    if grep -qEv '^(disk|part) *$' <<< "$inventory"; then
        ab_die 'Unmount all partitions and deactivate swap/encryption/RAID/LVM first.'
    fi
    lsblk -o NAME,SIZE,MODEL,PARTLABEL,FSTYPE "$dev"
}

ab_partition() {
    local label=$1
    local -a matches
    mapfile -t matches < <(lsblk -nrpo PATH,PARTLABEL "$dev" | awk -v name="$label" '$2==name {print $1}')
    [[ ${#matches[@]} == 1 && -b ${matches[0]} ]] || ab_die "Expected exactly one partition named $label."
    printf '%s\n' "${matches[0]}"
}

ab_confirm() {
    local answer
    printf '\n%s\n' "$1"
    read -r -p "Type SIL-$model to continue: " answer
    [[ $answer == "SIL-$model" ]] || ab_die 'Cancelled.'
}
