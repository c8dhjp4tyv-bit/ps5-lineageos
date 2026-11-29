#!/usr/bin/env bash
set -euo pipefail
tools=$(cd -- "$(dirname -- "$0")" && pwd)
cd -- "${PS5_MESA_WORKDIR:?Set PS5_MESA_WORKDIR to the Mesa work directory}"
export PS5_MESA_WORKDIR=$PWD
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
for it in 1 2 3 4 5 6 7 8; do
    rm -rf -- merged
    python3 "$tools/merge_bp.py" out-radv mesa3d merged > "$work/merge.out" 2>&1
    tail -1 "$work/merge.out"
    awk '$1 == "DIFF" {print $3}' "$work/merge.out" | sort -u > "$work/diffnames.txt"
    [[ -s $work/diffnames.txt ]] || { printf 'CONVERGED\n'; exit 0; }
    python3 - "$work/diffnames.txt" <<'PY'
import re
import sys
from pathlib import Path

config = Path('mesa3d/hermetic/android/aosp_mesa3d_ps5_radv.toml')
text = config.read_text()
have = set(re.findall(r'^"([^"]+)" = "radv_', text, re.M))
new = [name for name in Path(sys.argv[1]).read_text().splitlines() if name and name not in have]
if not new:
    raise SystemExit('NO NEW RENAMES')
i = text.index('[[config]]')
config.write_text(text[:i] + ''.join(f'"{name}" = "radv_{name}"\n' for name in new) + '\n' + text[i:])
PY
    bash "$tools/conv.sh" 3
done
printf 'Did not converge after eight passes.\n' >&2
exit 1
