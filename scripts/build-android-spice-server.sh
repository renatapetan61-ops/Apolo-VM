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
# Android has no POSIX shm_open API; use the NDK ASharedMemory API for
# SPICE's in-process statistics mapping. The final native link must add -landroid.
python3 - <<'PY'
from pathlib import Path
import re
path = Path("server/stat-file.c")
lines = path.read_text().splitlines()
if "#include <android/sharedmem.h>" not in lines:
    idx = lines.index("#include <sys/mman.h>") + 1
    lines[idx:idx] = ["#ifdef __ANDROID__", "#include <android/sharedmem.h>", "#endif"]

# Replace the POSIX shm_open allocation with Android's sized shared-memory API.
idx = next((i for i, line in enumerate(lines) if "if ((fd = shm_open(" in line), None)
if idx is None:
    raise SystemExit("SPICE Android patch: shm_open allocation line not found")
match = re.search(r"fd\s*=\s*(shm_open\(.*\))", lines[idx])
if not match:
    raise SystemExit("SPICE Android patch: cannot parse shm_open call")
indent = lines[idx][:len(lines[idx]) - len(lines[idx].lstrip())]
shm_call = match.group(1)
if shm_call.endswith("))"):
    shm_call = shm_call[:-1]
lines[idx:idx+1] = [
    indent + "#ifdef __ANDROID__",
    indent + 'fd = ASharedMemory_create("ApoloSPICEStats", shm_size);',
    indent + "#else",
    indent + "fd = " + shm_call + ";",
    indent + "#endif",
    indent + "if (fd == -1) {",
]

# POSIX shm_unlink is only needed on non-Android targets.
idx = next((i for i, line in enumerate(lines) if "shm_unlink(stat_file->shm_name);" in line), None)
if idx is None:
    raise SystemExit("SPICE Android patch: shm_unlink line not found")
indent = lines[idx][:len(lines[idx]) - len(lines[idx].lstrip())]
lines[idx:idx+1] = [indent + "#ifndef __ANDROID__", lines[idx], indent + "#endif"]

# Android ASharedMemory_create already receives the required size.
idx = next((i for i, line in enumerate(lines) if "if (ftruncate(fd, shm_size)" in line), None)
if idx is None:
    raise SystemExit("SPICE Android patch: ftruncate block not found")
indent = lines[idx][:len(lines[idx]) - len(lines[idx].lstrip())]
depth = 0
end = None
for j in range(idx, len(lines)):
    depth += lines[j].count("{") - lines[j].count("}")
    if j > idx and depth == 0:
        end = j
        break
if end is None:
    raise SystemExit("SPICE Android patch: ftruncate block is unbalanced")
lines[idx:idx] = [indent + "#ifndef __ANDROID__"]
lines.insert(end + 1, indent + "#endif")

# stat_file_unlink must not call the unavailable POSIX shm_unlink on Android.
unlink_fn = next((i for i, line in enumerate(lines) if "void stat_file_unlink(" in line), None)
if unlink_fn is None:
    raise SystemExit("SPICE Android patch: stat_file_unlink function not found")
idx = next((i for i in range(unlink_fn, len(lines)) if "shm_unlink(stat_file->shm_name);" in lines[i]), None)
if idx is None:
    raise SystemExit("SPICE Android patch: unlink function call not found")
indent = lines[idx][:len(lines[idx]) - len(lines[idx].lstrip())]
lines[idx:idx+1] = [indent + "#ifndef __ANDROID__", lines[idx], indent + "#endif"]
path.write_text("\n".join(lines) + "\n")
PY
# Android's realtime APIs are in libc, not a separate librt.
# Provide a tiny ARM64 archive to satisfy SPICE's Linux-specific -lrt probe.
# SPICE build-time code generation must execute natively on the runner.
mkdir -p "$PREFIX/bin"
GLIB_MKENUMS_HOST="$(command -v glib-mkenums)"
test -x "$GLIB_MKENUMS_HOST"
ln -sf "$GLIB_MKENUMS_HOST" "$PREFIX/bin/glib-mkenums"

mkdir -p "$PREFIX/lib"
printf 'void apolo_android_rt_compat(void) {}\n' > "$ROOT/rt-compat.c"
"$CC" -c "$ROOT/rt-compat.c" -o "$ROOT/rt-compat.o"
"$AR" rcs "$PREFIX/lib/librt.a" "$ROOT/rt-compat.o"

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
