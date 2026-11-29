#!/bin/bash
# Pulls the latest images from the build server, converts them to raw ext4 and rebuilds the QEMU test disk.
set -euo pipefail
Q=$(cd "$(dirname "$0")" && pwd); O=$Q/../out
for f in system vendor product system_ext; do
  scp -q -i ~/.ssh/serverhive_ed25519 -o IdentitiesOnly=yes -o BatchMode=yes rafanx1@waffle.serverhive.in:lineage24/out/target/product/prospero/$f.img $O/$f.img
  simg2img $O/$f.img $Q/root/images/$f.img
done
[ -f $Q/root/images/metadata.img ] || mkfs.ext4 -q -F -L metadata $Q/root/images/metadata.img 64M
rm -f $Q/disk.img; truncate -s 16G $Q/disk.img
parted -s $Q/disk.img mklabel gpt mkpart p1 1MiB 2MiB mkpart p2 2MiB 3MiB mkpart ps5android ext4 3MiB 100%
mkfs.ext4 -q -F -L ps5android -E offset=$((3*1024*1024)) -d $Q/root $Q/disk.img $(( 16*1024*1024 - 4*1024 ))k
echo "qemu disk ready"
