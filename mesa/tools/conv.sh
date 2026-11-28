#!/bin/bash
cd ~/ps5/android/mesa-work/mesa3d
rm -rf ../out-radv; mkdir -p ../out-radv
timeout 600 python3 ../meson/meson.py convert --config hermetic/android/aosp_mesa3d_ps5_radv.toml --platforms hermetic/android/platforms.toml --dependencies hermetic/android/dependencies.toml --project-dir . --output-dir ../out-radv 2>&1 | grep -vE "^WARNING: (The convert|No 'ar')" | tail -${1:-15}
