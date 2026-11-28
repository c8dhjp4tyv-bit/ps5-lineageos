#!/bin/bash
# one full iteration: generate -> patch rules -> regenerate with patch -> merge -> sync -> build ($1 = target)
set -e
cd ~/ps5/android/mesa-work
T=mesa3d/hermetic/android/aosp_mesa3d_ps5_radv.toml
sed -i 's#^patch_files = .*#patch_files = []#' $T
./conv.sh 2 >/dev/null
python3 tools/make_patch.py
sed -i 's#^patch_files = .*#patch_files = ["patches/ps5_radv_fixups.patch"]#' $T
./conv.sh 2 | grep -E "ERROR|rror" || true
rm -rf merged; python3 tools/merge_bp.py out-radv mesa3d merged | tail -1
tools/sync-build.sh ${1:-vulkan.radv}
