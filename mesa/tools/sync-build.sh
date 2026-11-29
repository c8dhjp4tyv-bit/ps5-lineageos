#!/bin/bash
# sync merged Mesa files + hermetic configs to the server tree and build one target; usage: sync-build.sh <target>
set -e
K=~/.ssh/serverhive_ed25519; H=rafanx1@waffle.serverhive.in
cd ~/ps5/android/mesa-work
ssh -n -i $K $H 'ps -u rafanx1 -o cmd | grep -E "[s]oong_ui|[n]inja|[b]acon" | head -1' | grep . && { echo "BUILD RUNNING ON SERVER"; exit 1; }
tar -C merged -cf - . | ssh -i $K $H 'tar -C ~/lineage24/external/mesa3d -xf -'
tar -C mesa3d -cf - hermetic | ssh -i $K $H 'tar -C ~/lineage24/external/mesa3d -xf -'
ssh -n -i $K $H "cat > ~/ps5-radv.sh <<EOS
#!/bin/bash
cd ~/lineage24
export LC_ALL=C SOONG_NINJA=ninja
source build/envsetup.sh >/dev/null 2>&1
breakfast prospero userdebug >/dev/null 2>&1
m $1 > ~/ps5-radv.log 2>&1
echo EXIT=\\\$? >> ~/ps5-radv.log
EOS
chmod +x ~/ps5-radv.sh; rm -f ~/ps5-radv.log; nohup setsid ~/ps5-radv.sh >/dev/null 2>&1 < /dev/null &"
echo started
