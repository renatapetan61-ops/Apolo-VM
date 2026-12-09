#!/usr/bin/env bash
set -euo pipefail
PIXMAN_VERSION=0.44.2
ANDROID_API=26
ABI=arm64-v8a
: "${ANDROID_SDK_ROOT:?ANDROID_SDK_ROOT must point to the Android SDK}"
NDK="$ANDROID_SDK_ROOT/ndk/27.2.12479018"
TOOLCHAIN="$NDK/toolchains/llvm/prebuilt/linux-x86_64"
CC="$TOOLCHAIN/bin/aarch64-linux-android$ANDROID_API-clang"
CXX="$TOOLCHAIN/bin/aarch64-linux-android$ANDROID_API-clang++"
AR="$TOOLCHAIN/bin/llvm-ar"
RANLIB="$TOOLCHAIN/bin/llvm-ranlib"
STRIP="$TOOLCHAIN/bin/llvm-strip"
for tool in "$CC" "$CXX" "$AR" "$RANLIB" "$STRIP"; do
  test -x "$tool" || { echo "Missing NDK tool: $tool" >&2; exit 1; }
done
ROOT="$RUNNER_TEMP/apolo-android-deps"
mkdir -p "$ROOT/src" "$ROOT/prefix/$ABI"
cd "$ROOT/src"
curl --fail --location --retry 3 "https://www.cairographics.org/releases/pixman-$PIXMAN_VERSION.tar.gz" -o "pixman-$PIXMAN_VERSION.tar.gz"
tar -xzf "pixman-$PIXMAN_VERSION.tar.gz"
cd "pixman-$PIXMAN_VERSION"
cat > android-arm64.ini <<EOF
[binaries]
c = '$CC'
cpp = '$CXX'
ar = '$AR'
ranlib = '$RANLIB'
strip = '$STRIP'
pkg-config = 'pkg-config'

[host_machine]
system = 'android'
cpu_family = 'aarch64'
cpu = 'aarch64'
endian = 'little'

[properties]
needs_exe_wrapper = true

[built-in options]
c_args = ['-D__ANDROID_API__=$ANDROID_API']
cpp_args = ['-D__ANDROID_API__=$ANDROID_API']
c_link_args = ['-Wl,-z,max-page-size=16384']
cpp_link_args = ['-Wl,-z,max-page-size=16384']
EOF
meson setup build-android --cross-file android-arm64.ini --prefix="$ROOT/prefix/$ABI" --default-library=static -Dgtk=disabled -Dlibpng=disabled -Dtests=disabled -Ddemos=disabled
meson compile -C build-android
meson install -C build-android
test -f "$ROOT/prefix/$ABI/lib/libpixman-1.a"
test -f "$ROOT/prefix/$ABI/include/pixman-1/pixman.h"
file "$ROOT/prefix/$ABI/lib/libpixman-1.a"
echo "PASS: Pixman $PIXMAN_VERSION cross-built for Android $ABI (API $ANDROID_API)."
