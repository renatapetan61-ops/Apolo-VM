#!/usr/bin/env bash
set -euo pipefail
API="${ANDROID_API:-26}"
ABI=arm64-v8a
: "${ANDROID_SDK_ROOT:?ANDROID_SDK_ROOT is required}"
NDK="$ANDROID_SDK_ROOT/ndk/27.2.12479018"
TC="$NDK/toolchains/llvm/prebuilt/linux-x86_64"
HOST=aarch64-linux-android
CC="$TC/bin/${HOST}${API}-clang"
CXX="$TC/bin/${HOST}${API}-clang++"
AR="$TC/bin/llvm-ar"
RANLIB="$TC/bin/llvm-ranlib"
STRIP="$TC/bin/llvm-strip"
ROOT="${RUNNER_TEMP:-/tmp}/apolo-android-deps"
PREFIX="$ROOT/prefix/$ABI"
SRC="$ROOT/src"
mkdir -p "$PREFIX" "$SRC"
export CC CXX AR RANLIB STRIP
export CFLAGS="-O2 -fPIC -D_FILE_OFFSET_BITS=64 -I$PREFIX/include"
export CXXFLAGS="$CFLAGS"
export CPPFLAGS="-I$PREFIX/include"
export LDFLAGS="-L$PREFIX/lib -Wl,-z,max-page-size=16384"
export PKG_CONFIG="$(command -v pkg-config)"
export PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig:$PREFIX/share/pkgconfig"
export PKG_CONFIG_LIBDIR="$PKG_CONFIG_PATH"
export PATH="$PREFIX/bin:$TC/bin:$PATH"

cat > "$ROOT/android-arm64.ini" <<EOF
[binaries]
c = '$CC'
cpp = '$CXX'
ar = '$AR'
ranlib = '$RANLIB'
strip = '$STRIP'
pkg-config = '$PKG_CONFIG'

[host_machine]
system = 'android'
cpu_family = 'aarch64'
cpu = 'aarch64'
endian = 'little'

[properties]
needs_exe_wrapper = true
pkg_config_libdir = ['$PREFIX/lib/pkgconfig', '$PREFIX/share/pkgconfig']

[built-in options]
c_args = ['-fPIC', '-D_FILE_OFFSET_BITS=64', '-I$PREFIX/include']
cpp_args = ['-fPIC', '-D_FILE_OFFSET_BITS=64', '-I$PREFIX/include']
c_link_args = ['-L$PREFIX/lib', '-Wl,-z,max-page-size=16384']
cpp_link_args = ['-L$PREFIX/lib', '-Wl,-z,max-page-size=16384']
EOF

cd "$SRC"
# OpenSSL is a required SPICE Server dependency.
curl -fL --retry 3 https://www.openssl.org/source/openssl-3.5.4.tar.gz -o openssl.tar.gz
tar -xzf openssl.tar.gz
cd openssl-3.5.4
export ANDROID_NDK_ROOT="$NDK"
./Configure android-arm64 -D__ANDROID_API__="$API" no-shared no-tests no-engine --prefix="$PREFIX" --openssldir="$PREFIX/ssl"
make -j2
make install_sw
cd "$SRC"

# zlib, built as PIC static archive for inclusion in the QEMU shared engine.
curl -fL --retry 3 https://github.com/madler/zlib/releases/download/v1.3.1/zlib-1.3.1.tar.gz -o zlib.tar.gz
tar -xzf zlib.tar.gz
cmake -S zlib-1.3.1 -B zlib-build \
  -DCMAKE_TOOLCHAIN_FILE="$NDK/build/cmake/android.toolchain.cmake" \
  -DANDROID_ABI="$ABI" -DANDROID_PLATFORM="android-$API" \
  -DCMAKE_INSTALL_PREFIX="$PREFIX" -DCMAKE_BUILD_TYPE=Release \
  -DBUILD_SHARED_LIBS=OFF -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
  -DZLIB_BUILD_EXAMPLES=OFF
cmake --build zlib-build --parallel 2
cmake --install zlib-build
cd "$SRC"

# libjpeg-turbo supplies the JPEG codec used by the SPICE server.
curl -fL --retry 3 https://github.com/libjpeg-turbo/libjpeg-turbo/releases/download/3.1.3/libjpeg-turbo-3.1.3.tar.gz -o jpeg-turbo.tar.gz
tar -xzf jpeg-turbo.tar.gz
cmake -S libjpeg-turbo-3.1.3 -B jpeg-build \
  -DCMAKE_TOOLCHAIN_FILE="$NDK/build/cmake/android.toolchain.cmake" \
  -DANDROID_ABI="$ABI" -DANDROID_PLATFORM="android-$API" \
  -DCMAKE_INSTALL_PREFIX="$PREFIX" -DCMAKE_BUILD_TYPE=Release \
  -DENABLE_SHARED=OFF -DENABLE_STATIC=ON -DWITH_SIMD=OFF \
  -DWITH_TURBOJPEG=OFF -DWITH_TESTS=OFF -DWITH_TOOLS=OFF \
  -DCMAKE_POSITION_INDEPENDENT_CODE=ON
cmake --build jpeg-build --parallel 2
cmake --install jpeg-build
cd "$SRC"

# SPICE Server 0.16.0. Optional desktop/audio/USB integrations are disabled
# intentionally; QEMU will provide the display server over the local socket.
curl -fL --retry 3 https://www.spice-space.org/download/releases/spice-0.16.0.tar.bz2 -o spice-server.tar.bz2
tar -xjf spice-server.tar.bz2
cd spice-0.16.0
echo "0.16.0" > .tarball-version
# Android bionic exposes POSIX shared-memory calls via sys/mman.h.
python3 - <<'PY'
from pathlib import Path
path = Path("server/stat-file.c")
source = path.read_text()
if "#include <sys/mman.h>" not in source:
    lines = source.splitlines()
    index = next((i for i, line in enumerate(lines) if line.startswith("#include")), None)
    if index is None:
        raise SystemExit("SPICE Android patch: include block not found")
    lines.insert(index, "#include <sys/mman.h>")
    path.write_text("\\n".join(lines) + "\\n")
PY
# Android bionic exports realtime APIs from libc and has no separate librt.
# A zero-member archive satisfies upstream's Linux-oriented -lrt probe safely.
mkdir -p "$PREFIX/lib"
"$AR" rcs "$PREFIX/lib/librt.a"
# GLib's .pc exports a target-prefix path for this build-time generator.
# SPICE needs a native executable, so redirect it to the runner's host tool.
mkdir -p "$PREFIX/bin"
GLIB_MKENUMS_HOST="$(command -v glib-mkenums)"
test -x "$GLIB_MKENUMS_HOST"
ln -sf "$GLIB_MKENUMS_HOST" "$PREFIX/bin/glib-mkenums"
meson setup build-android . \
  --cross-file "$ROOT/android-arm64.ini" --prefix="$PREFIX" \
  --default-library=static -Dtests=false -Dgstreamer=no \
  -Dlz4=false -Dsasl=false -Dopus=disabled -Dsmartcard=disabled \
  -Dmanual=false -Dstatistics=false -Dextra-checks=false \
  -Dalignment-checks=false -Dinstrumentation=no
meson compile -C build-android
meson install -C build-android

test -f "$PREFIX/lib/libcrypto.a"
test -f "$PREFIX/lib/libssl.a"
test -f "$PREFIX/lib/libz.a"
test -f "$PREFIX/lib/libjpeg.a"
test -f "$PREFIX/lib/libspice-server.a"
echo "PASS: OpenSSL, zlib, libjpeg-turbo and SPICE Server built for Android $ABI API $API."
