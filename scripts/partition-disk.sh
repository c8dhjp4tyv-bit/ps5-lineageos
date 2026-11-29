#!/usr/bin/env bash
# Read-only preflight. Never shrink, partition or format an existing disk here.
set -euo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/disk-common.sh"
[[ $# == 1 ]] || ps5_die 'Usage: partition-disk.sh <USB disk by-id> (read-only)'
ps5_select_disk "$1"
boot=$(ps5_partition boot vfat)
android=$(ps5_partition ps5android ext4)
printf 'Prepared disk: %s\nBoot partition: %s\nAndroid data partition: %s\nNo disk changes made.\n' "$PS5_DISK" "$boot" "$android"
