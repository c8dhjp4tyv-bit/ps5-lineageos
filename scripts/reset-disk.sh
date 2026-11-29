#!/usr/bin/env bash
# Deliberately do not offer an unattended whole-disk overwrite.
printf '%s\n' 'The machine-specific factory reset helper has been retired.' \
    'No data was written. See scripts/README.md for recovery and disk preparation.' >&2
exit 1
