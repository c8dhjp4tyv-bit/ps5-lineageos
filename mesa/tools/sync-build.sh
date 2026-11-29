#!/usr/bin/env bash
# Install generated Mesa metadata in an explicitly selected build tree.
set -euo pipefail
host=${PS5_BUILD_HOST:?Set PS5_BUILD_HOST to an SSH host alias}
work=${PS5_MESA_WORKDIR:?Set PS5_MESA_WORKDIR to the local Mesa work directory}
tree=${PS5_REMOTE_TREE:-lineage24}
target=${1:?Pass an Android module or build target}
[[ $host =~ ^[a-zA-Z0-9][a-zA-Z0-9._@-]*$ && $tree =~ ^[a-zA-Z0-9][a-zA-Z0-9._/-]*$ && $tree != *..* && $target =~ ^[a-zA-Z0-9][a-zA-Z0-9._+-]*$ ]] || exit 2
cd -- "$work"
ssh -n -o BatchMode=yes "$host" "cd \"\$HOME/$tree\" && test -d external/mesa3d && ! ps -u \"\$USER\" -o comm= | grep -xE 'soong_ui|ninja|bacon'"
tar -C merged -cf - . | ssh -o BatchMode=yes "$host" "tar -C \"\$HOME/$tree/external/mesa3d\" -xf -"
tar -C mesa3d -cf - hermetic | ssh -o BatchMode=yes "$host" "tar -C \"\$HOME/$tree/external/mesa3d\" -xf -"
ssh -n -o BatchMode=yes "$host" "bash -l -c 'set -e; cd \"\$HOME/$tree\"; source build/envsetup.sh; breakfast prospero userdebug; m $target'"
