#!/bin/bash
# one full iteration: generate -> patch rules -> regenerate with patch -> merge -> sync -> build ($1 = target)
set -euo pipefail
tools=$(cd -- "$(dirname -- "$0")" && pwd)
cd -- "${PS5_MESA_WORKDIR:?Set PS5_MESA_WORKDIR to the Mesa work directory}"
export PS5_MESA_WORKDIR=$PWD
T=mesa3d/hermetic/android/aosp_mesa3d_ps5_radv.toml
sed -i 's#^patch_files = .*#patch_files = []#' "$T"
bash "$tools/conv.sh" 2 >/dev/null
python3 "$tools/make_patch.py"
sed -i 's#^patch_files = .*#patch_files = ["patches/ps5_radv_fixups.patch"]#' "$T"
bash "$tools/conv.sh" 2
rm -rf -- merged
python3 "$tools/merge_bp.py" out-radv mesa3d merged | tail -1
bash "$tools/sync-build.sh" "${1:-vulkan.radv}"
