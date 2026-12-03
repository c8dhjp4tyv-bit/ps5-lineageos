#!/usr/bin/env bash
#
# SPDX-FileCopyrightText: The LineageOS Project
# SPDX-License-Identifier: Apache-2.0
#
# Build the FFmpeg decoder libraries that libprospero_avc links against, from
# the pinned release tarball, with the clang and NDK sysroot of an Android tree.
#
# usage: build-ffmpeg.sh <android-tree> <work-dir>
# libavcodec.so, libavformat.so, libavutil.so and libprospero_avc.so are installed to
# <work-dir>/install/lib.
set -euo pipefail

version=8.0.1
sha256=05ee0b03119b45c0bdb4df654b96802e909e0a752f72e4fe3794f487229e5a41
fingerprint=FCF986EA15E6E293A5644F10B4322F04D67658D8
api=34

[[ $# == 2 ]] || { sed -n '9,11p' "$0" | sed 's/^# \?//' >&2; exit 2; }
tree=$(realpath -e -- "$1")
work=$(realpath -m -- "$2")
src_dir=$(dirname "$(realpath -e -- "${BASH_SOURCE[0]}")")
tarball=ffmpeg-$version.tar.xz

clang=$(find "$tree/prebuilts/clang/host/linux-x86" -maxdepth 1 -name 'clang-r*' | sort | tail -n 1)
sysroot=$tree/out/soong/ndk/sysroot
vk_headers=$tree/external/vulkan-headers/include
[[ -x $clang/bin/clang && -d $sysroot/usr/lib/x86_64-linux-android/$api && -d $vk_headers ]] \
    || { echo "missing clang, NDK sysroot (m ndk) or vulkan headers in $tree" >&2; exit 1; }

mkdir -p "$work"
cd "$work"

if [[ ! -f $tarball ]]; then
    curl -sSfL -o "$tarball" "https://ffmpeg.org/releases/$tarball"
fi
echo "$sha256  $tarball" | sha256sum -c -

# The tarball hash above pins the release; also check the upstream signature.
if command -v gpg >/dev/null; then
    gnupg=$(mktemp -d)
    trap 'rm -rf "$gnupg"' EXIT
    curl -sSfL -o "$tarball.asc" "https://ffmpeg.org/releases/$tarball.asc"
    GNUPGHOME=$gnupg gpg --batch --quiet --keyserver hkps://keyserver.ubuntu.com --recv-keys "$fingerprint"
    GNUPGHOME=$gnupg gpg --batch --status-fd 1 --verify "$tarball.asc" "$tarball" 2>/dev/null \
        | grep -q "VALIDSIG $fingerprint" || { echo "bad FFmpeg signature" >&2; exit 1; }
fi

rm -rf src build install bin
mkdir -p src build install bin
tar -xf "$tarball" -C src --strip-components=1

# The NDK sysroot of the tree has the shared-object start files only, so the
# wrapper adds them itself when it links a library and links test programs bare.
crt=$(dirname "$(find "$sysroot/usr/lib/x86_64-linux-android" -name crtbegin_so.o | sort | tail -n 1)")
bionic=$tree/out/soong/.intermediates/bionic/libc
exe_pre=$bionic/crtbegin_dynamic/android_x86_64/crtbegin_dynamic.o
exe_post=$bionic/crtend_android/android_x86_64/crtend_android.o
[[ -f $exe_pre && -f $exe_post ]] || { exe_pre=; exe_post=; }
cat > bin/android-clang <<EOF
#!/bin/sh
link=1
shared=0
for a in "\$@"; do
    case "\$a" in
        -c|-E|-S) link=0 ;;
        -shared) shared=1 ;;
    esac
done
pre=
post=
if [ \$link = 1 ] && [ \$shared = 1 ]; then
    pre="$crt/crtbegin_so.o"
    post="$crt/crtend_so.o"
elif [ \$link = 1 ]; then
    pre="$exe_pre"
    post="$exe_post"
fi
exec "$clang/bin/clang" --target=x86_64-linux-android$api --sysroot="$sysroot" \\
    -fuse-ld=lld -nostartfiles -isystem "$vk_headers" \\
    -B"$sysroot/usr/lib/x86_64-linux-android/$api" -L"$sysroot/usr/lib/x86_64-linux-android/$api" \\
    \$pre "\$@" \$post
EOF
chmod +x bin/android-clang

# Vulkan comes from the NDK stub library and the tree's Vulkan headers.
mkdir -p pkgconfig
cat > pkgconfig/vulkan.pc <<EOF
Name: vulkan
Description: Vulkan loader
Version: 1.3.300
Libs: -lvulkan
Cflags: -isystem $vk_headers
EOF

cd build
PKG_CONFIG_PATH=$work/pkgconfig PKG_CONFIG_LIBDIR=$work/pkgconfig \
../src/configure \
    --target-os=android --arch=x86_64 --enable-cross-compile \
    --cc="$work/bin/android-clang" --ld="$work/bin/android-clang" \
    --ar="$clang/bin/llvm-ar" --nm="$clang/bin/llvm-nm" --strip="$clang/bin/llvm-strip" \
    --prefix="$work/install" \
    --enable-shared --disable-static --enable-pic \
    --disable-programs --disable-everything --disable-autodetect --disable-network --disable-doc \
    --disable-debug --disable-x86asm --disable-avdevice --disable-avfilter \
    --disable-swscale --disable-swresample \
    --enable-vulkan --enable-decoder=h264 --enable-hwaccel=h264_vulkan \
    --enable-demuxer=mov --enable-protocol=file

make -j"$(nproc)"
make install

# The native decoder bridge, linked against the libraries built above.
"$work/bin/android-clang" -shared -fPIC -O2 -Wall -Wextra -Werror \
    -I"$work/install/include" -I"$src_dir" \
    -o "$work/install/lib/libprospero_avc.so" "$src_dir/prospero_avc.c" \
    -L"$work/install/lib" -Wl,--as-needed -lavcodec -lavutil -lvulkan -ldl -lm

# The decode check used on the console (needs the platform's bionic start files).
if [[ -n $exe_pre ]]; then
    mkdir -p "$work/install/bin"
    "$work/bin/android-clang" -O2 -fPIE -pie -Wl,-dynamic-linker,/system/bin/linker64 \
        -I"$work/install/include" -I"$src_dir" \
        -o "$work/install/bin/vcn_decode_check" "$src_dir/tests/vcn_decode_check.c" "$src_dir/prospero_avc.c" \
        -L"$work/install/lib" -Wl,--as-needed -lavformat -lavcodec -lavutil -lvulkan -ldl -lm
fi

ls -l "$work/install/lib"/*.so "$work/install/bin"/* 2>/dev/null
