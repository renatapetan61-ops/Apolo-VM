#!/usr/bin/env bash
set -euo pipefail

# Build the foundational GLib + SPICE protocol stack for Android arm64-v8a.
# Pixman is built by build-android-pixman.sh in the same workflow.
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
export CFLAGS="-O2 -fPIC -D_FILE_OFFSET_BITS=64 -I$PREFIX/include -Wno-error=macro-redefined"
export CXXFLAGS="$CFLAGS"
export CPPFLAGS="-I$PREFIX/include"
export LDFLAGS="-L$PREFIX/lib -Wl,-z,max-page-size=16384"
export PKG_CONFIG="$(command -v pkg-config)"
export PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig:$PREFIX/share/pkgconfig"
export PKG_CONFIG_LIBDIR="$PKG_CONFIG_PATH"
export PKG_CONFIG_SYSROOT_DIR=""
export PATH="$PREFIX/bin:$PATH"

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
# libffi is required by GLib's GObject implementation.
curl -fL --retry 3 https://github.com/libffi/libffi/releases/download/v3.4.8/libffi-3.4.8.tar.gz -o libffi.tar.gz
tar -xzf libffi.tar.gz
cd libffi-3.4.8
./configure --host="$HOST" --prefix="$PREFIX" --disable-shared --enable-static --disable-docs
make -j2
make install
pkg-config --modversion libffi
cd "$SRC"

# PCRE2 is GLib's regular-expression engine.
curl -fL --retry 3 https://github.com/PCRE2Project/pcre2/releases/download/pcre2-10.45/pcre2-10.45.tar.gz -o pcre2.tar.gz
tar -xzf pcre2.tar.gz
cmake -S pcre2-10.45 -B pcre2-build \
  -DCMAKE_TOOLCHAIN_FILE="$NDK/build/cmake/android.toolchain.cmake" \
  -DANDROID_ABI="$ABI" -DANDROID_PLATFORM="android-$API" \
  -DCMAKE_INSTALL_PREFIX="$PREFIX" -DCMAKE_BUILD_TYPE=Release \
  -DBUILD_SHARED_LIBS=OFF -DPCRE2_BUILD_TESTS=OFF \
  -DPCRE2_BUILD_PCRE2GREP=OFF -DPCRE2_BUILD_PCRE2TEST=OFF \
  -DPCRE2_SUPPORT_JIT=OFF -DPCRE2_STATIC_PIC=ON
cmake --build pcre2-build --parallel 2
cmake --install pcre2-build
pkg-config --modversion libpcre2-8
cd "$SRC"

# Android's bionic libc does not provide the GNU iconv interface GLib probes.
curl -fL --retry 3 https://ftp.gnu.org/pub/gnu/libiconv/libiconv-1.18.tar.gz -o libiconv.tar.gz
tar -xzf libiconv.tar.gz
cd libiconv-1.18
./configure --host="$HOST" --prefix="$PREFIX" --disable-shared --enable-static
make -j2
make install
mkdir -p "$PREFIX/lib/pkgconfig"
cat > "$PREFIX/lib/pkgconfig/iconv.pc" <<EOF
prefix=$PREFIX
exec_prefix=\${prefix}
libdir=\${prefix}/lib
includedir=\${prefix}/include
Name: iconv
Description: GNU iconv for Android
Version: 1.18
Libs: -L\${libdir} -liconv
Cflags: -I\${includedir}
EOF
pkg-config --modversion iconv
cd "$SRC"

# GLib runtime foundation.
curl -fL --retry 3 https://download.gnome.org/sources/glib/2.84/glib-2.84.4.tar.xz -o glib.tar.xz
tar -xJf glib.tar.xz
meson setup glib-2.84.4/build-android glib-2.84.4 \
  --cross-file "$ROOT/android-arm64.ini" --prefix="$PREFIX" \
  --default-library=static \
  -Dtests=false -Dinstalled_tests=false -Dintrospection=disabled \
  -Dgtk_doc=false -Dman-pages=disabled -Dselinux=disabled \
  -Dlibmount=disabled -Dsysprof=disabled -Dnls=disabled \
  -Dglib_debug=disabled -Dglib_assert=false -Dglib_checks=false
meson compile -C glib-2.84.4/build-android
meson install -C glib-2.84.4/build-android
cd "$SRC"

# SPICE protocol headers and generated protocol metadata.
curl -fL --retry 3 https://www.spice-space.org/download/releases/spice-protocol-0.14.5.tar.xz -o spice-protocol.tar.xz
tar -xJf spice-protocol.tar.xz
meson setup spice-protocol-0.14.5/build-android spice-protocol-0.14.5 \
  --cross-file "$ROOT/android-arm64.ini" --prefix="$PREFIX" \
  --default-library=static -Dtests=false
meson compile -C spice-protocol-0.14.5/build-android
meson install -C spice-protocol-0.14.5/build-android

test -f "$PREFIX/lib/libffi.a"
test -f "$PREFIX/lib/libiconv.a"
test -f "$PREFIX/lib/libpcre2-8.a"
test -f "$PREFIX/lib/libglib-2.0.a"
test -f "$PREFIX/lib/libgobject-2.0.a"
test -f "$PREFIX/include/spice-1/spice/protocol.h" || test -f "$PREFIX/include/spice-1/spice/enums.h"
echo "PASS: libffi, PCRE2, GLib and SPICE Protocol built for Android $ABI API $API."
