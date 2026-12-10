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
export LDFLAGS="-L$PREFIX/lib -Wl,-z,max-page-size=16384 -landroid"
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
c_link_args = ['-L$PREFIX/lib', '-Wl,-z,max-page-size=16384', '-landroid']
cpp_link_args = ['-L$PREFIX/lib', '-Wl,-z,max-page-size=16384', '-landroid']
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
source = path.read_text()

if "#include <android/sharedmem.h>" not in source:
    source = source.replace(
        "#include <sys/mman.h>",
        "#include <sys/mman.h>\\n#ifdef __ANDROID__\\n#include <android/sharedmem.h>\\n#endif",
        1,
    )

source, n = re.subn(
    r"(?m)^(?P<i>[ \\t]*)int fd;[ \\t]*$",
    lambda m: m.group("i") + "#ifndef __ANDROID__\\n" + m.group("i") +
              "int fd;\\n" + m.group("i") + "#endif",
    source, count=1,
)
if n != 1:
    raise SystemExit("SPICE Android patch: fd declaration not found")

# Replace the complete POSIX shm allocation sequence with an Android
# ASharedMemory file descriptor mapped with MAP_SHARED.
pattern = re.compile(
    r"(?ms)^(?P<i>[ \\t]*)shm_unlink\\(stat_file->shm_name\\);\\s*"
    r"(?P<body>if \\(\\(fd = shm_open\\(.*?^ (?P=i)close\\(fd\\);)"
)
m = pattern.search(source)
if not m:
    # Some release tarballs indent the first statement differently; locate
    # shm_open and consume through its matching close(fd) line.
    start = source.find("shm_open(stat_file->shm_name")
    if start < 0:
        raise SystemExit("SPICE Android patch: shm_open call not found")
    line_start = source.rfind("\\n", 0, start) + 1
    close = re.search(r"(?m)^[ \\t]*close\\(fd\\);", source[start:])
    if not close:
        raise SystemExit("SPICE Android patch: close(fd) after shm_open not found")
    end = start + close.end()
    indent = re.match(r"[ \\t]*", source[line_start:]).group(0)
    old = source[line_start:end]
else:
    indent = m.group("i")
    line_start, end = m.start(), m.end()
    old = source[line_start:end]

android = (
    indent + "#ifdef __ANDROID__\\n"
    + indent + "int fd = ASharedMemory_create(\"ApoloSPICEStats\", shm_size);\\n"
    + indent + "if (fd < 0) {\\n"
    + indent + "    spice_error(\"statistics ASharedMemory_create failed, %s\", strerror(errno));\\n"
    + indent + "    goto cleanup;\\n"
    + indent + "}\\n"
    + indent + "stat_file->stat = (SpiceStat *)mmap(NULL, shm_size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);\\n"
    + indent + "close(fd);\\n"
    + indent + "#else\\n"
    + old + "\\n"
    + indent + "#endif"
)
source = source[:line_start] + android + source[end:]

# Android ashmem objects are anonymous descriptors, not POSIX named shm.
source, n = re.subn(
    r"(?m)^(?P<i>[ \\t]*)shm_unlink\\(stat_file->shm_name\\);",
    lambda m: m.group("i") + "#ifndef __ANDROID__\\n" + m.group(0) +
              "\\n" + m.group("i") + "#endif",
    source,
)
if n < 2:
    raise SystemExit(f"SPICE Android patch: expected allocation and cleanup shm_unlink, found {n}")

path.write_text(source)
PY# Android's realtime APIs are in libc, not a separate librt.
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
