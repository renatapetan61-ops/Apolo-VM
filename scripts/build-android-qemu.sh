#!/usr/bin/env bash
set -euo pipefail

QEMU_VERSION=10.0.2
API="${ANDROID_API:-26}"
ABI=arm64-v8a
: "${ANDROID_SDK_ROOT:?ANDROID_SDK_ROOT is required}"
: "${RUNNER_TEMP:?RUNNER_TEMP is required}"

NDK="$ANDROID_SDK_ROOT/ndk/27.2.12479018"
TC="$NDK/toolchains/llvm/prebuilt/linux-x86_64"
HOST_PREFIX=aarch64-linux-android
CC="$TC/bin/${HOST_PREFIX}${API}-clang"
CXX="$TC/bin/${HOST_PREFIX}${API}-clang++"
AR="$TC/bin/llvm-ar"
RANLIB="$TC/bin/llvm-ranlib"
STRIP="$TC/bin/llvm-strip"
SYSROOT="$RUNNER_TEMP/apolo-android-deps/prefix/$ABI"
WORK="$RUNNER_TEMP/apolo-qemu-$QEMU_VERSION"
OUT="$RUNNER_TEMP/apolo-qemu-output/$ABI"

for f in "$CC" "$CXX" "$AR" "$RANLIB" "$STRIP"; do
  test -x "$f" || { echo "Missing NDK tool: $f" >&2; exit 1; }
done
for f in "$SYSROOT/include/glib-2.0/glib.h" "$SYSROOT/include/spice-1/spice/protocol.h" "$SYSROOT/lib/libspice-server.a" "$SYSROOT/lib/libpixman-1.a"; do
  test -f "$f" || { echo "Missing dependency from SPICE sysroot: $f" >&2; exit 1; }
done

mkdir -p "$WORK" "$OUT/bin"
export CC CXX AR RANLIB STRIP
export CFLAGS="-O2 -fPIC -D_FILE_OFFSET_BITS=64 -D__ANDROID_API__=$API -I$SYSROOT/include -I$SYSROOT/include/glib-2.0 -I$SYSROOT/lib/glib-2.0/include"
export CXXFLAGS="$CFLAGS"
export CPPFLAGS="-I$SYSROOT/include -I$SYSROOT/include/glib-2.0 -I$SYSROOT/lib/glib-2.0/include"
export LDFLAGS="-L$SYSROOT/lib -Wl,-z,max-page-size=16384 -landroid"
export PKG_CONFIG_PATH="$SYSROOT/lib/pkgconfig:$SYSROOT/share/pkgconfig"
export PKG_CONFIG_LIBDIR="$PKG_CONFIG_PATH"
export PKG_CONFIG_SYSROOT_DIR=""
# QEMU configure discovers binutils by prefixing their tool names.
# Map the NDK's LLVM tools to the target-prefixed names QEMU expects.
mkdir -p "$WORK/bin"
for tool in ar ranlib strip nm objcopy objdump readelf; do
  ln -sf "$TC/bin/llvm-$tool" "$WORK/bin/aarch64-linux-android-$tool"
done
ln -sf "$CC" "$WORK/bin/aarch64-linux-android-gcc"
ln -sf "$CXX" "$WORK/bin/aarch64-linux-android-g++"
export PATH="$WORK/bin:$TC/bin:$PATH"

# QEMU and Meson must see the static dependency closure, not just the top-level
# spice-server archive. This wrapper asks pkgconf to emit Libs.private as well.
mkdir -p "$WORK/bin"
cat > "$WORK/bin/pkg-config-static" <<'EOF'
#!/usr/bin/env bash
exec /usr/bin/pkg-config --static "$@"
EOF
chmod +x "$WORK/bin/pkg-config-static"
export PKG_CONFIG="$WORK/bin/pkg-config-static"

pkg-config --modversion glib-2.0
pkg-config --modversion pixman-1
pkg-config --modversion spice-server
pkg-config --static --libs spice-server

cd "$WORK"
curl --fail --location --retry 3 "https://download.qemu.org/qemu-$QEMU_VERSION.tar.xz" -o "qemu-$QEMU_VERSION.tar.xz"
tar -xJf "qemu-$QEMU_VERSION.tar.xz"
cd "qemu-$QEMU_VERSION"
test "$(sed -n '1p' VERSION)" = "$QEMU_VERSION"

mkdir build-android
cd build-android
../configure \
  --target-list=aarch64-softmmu,x86_64-softmmu \
  --cross-prefix="$WORK/bin/aarch64-linux-android-" \
  --cc="$CC" --host-cc=cc --cpu=aarch64 \
  --enable-tcg --enable-spice \
  --disable-gtk --disable-sdl --disable-opengl --disable-vnc \
  --disable-docs --disable-tools --disable-guest-agent \
  --disable-kvm --disable-xen --disable-slirp \
  --disable-werror \
  --extra-cflags="$CFLAGS" \
  --extra-ldflags="$LDFLAGS"

# Fail closed if the configure/Meson result did not retain the requested
# guest targets, TCG accelerator and SPICE server dependency.
grep -Eq '^CONFIG_TCG=y$' config-host.mak || { echo "TCG was not enabled" >&2; exit 1; }
grep -Eq '^CONFIG_SPICE=y$' config-host.mak || { echo "SPICE was not enabled" >&2; exit 1; }
grep -q 'aarch64-softmmu' config-host.mak
grep -q 'x86_64-softmmu' config-host.mak

ninja -j2
for binary in qemu-system-aarch64 qemu-system-x86_64; do
  test -x "$binary"
  "$STRIP" --strip-unneeded "$binary"
  install -m 0755 "$binary" "$OUT/bin/$binary"
done

"$TC/bin/llvm-readelf" -h "$OUT/bin/qemu-system-aarch64" | grep -q 'AArch64'
"$TC/bin/llvm-readelf" -h "$OUT/bin/qemu-system-x86_64" | grep -q 'AArch64'
"$TC/bin/llvm-readelf" -l "$OUT/bin/qemu-system-aarch64" | grep -q 'LOAD'
"$TC/bin/llvm-readelf" -l "$OUT/bin/qemu-system-x86_64" | grep -q 'LOAD'

cat > "$OUT/BUILD-METADATA.txt" <<EOF
QEMU_VERSION=$QEMU_VERSION
ANDROID_ABI=$ABI
ANDROID_API=$API
ANDROID_NDK=27.2.12479018
GUEST_TARGETS=aarch64-softmmu,x86_64-softmmu
ACCELERATOR=TCG
DISPLAY_SERVER=SPICE
OUTPUT_KIND=Android ARM64 native QEMU executables (not standalone libqemu-system shared objects)
EOF
sha256sum "$OUT/bin/"* > "$OUT/SHA256SUMS"
echo "PASS: QEMU $QEMU_VERSION Android $ABI cross-build completed with TCG and SPICE."
