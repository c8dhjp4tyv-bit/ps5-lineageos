#!/bin/bash
cd ~/ps5/android/mesa-work
for it in 1 2 3 4 5 6 7 8; do
  rm -rf merged
  python3 tools/merge_bp.py out-radv mesa3d merged > /tmp/merge.out 2>&1
  tail -1 /tmp/merge.out
  grep '^DIFF' /tmp/merge.out | awk '{print $3}' | sort -u > /tmp/diffnames.txt
  [ -s /tmp/diffnames.txt ] || { echo CONVERGED; exit 0; }
  python3 - <<'PY'
import re,os
p=os.path.expanduser('~/ps5/android/mesa-work/mesa3d/hermetic/android/aosp_mesa3d_ps5_radv.toml')
s=open(p).read()
have=set(re.findall(r'^"([^"]+)" = "radv_',s,re.M))
new=[l.strip() for l in open('/tmp/diffnames.txt') if l.strip() and l.strip() not in have]
if not new: print('NO NEW RENAMES'); raise SystemExit(3)
i=s.index('[[config]]')
s=s[:i]+''.join(f'"{n}" = "radv_{n}"\n' for n in new)+'\n'+s[i:]
open(p,'w').write(s)
PY
  [ $? -eq 0 ] || exit 3
  ./conv.sh 3 | grep -E "ERROR|WARNING: Dropped" 
done
