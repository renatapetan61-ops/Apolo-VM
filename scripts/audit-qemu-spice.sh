#!/usr/bin/env bash
set -euo pipefail
VERSION=10.0.2
ARCHIVE="qemu-$VERSION.tar.xz"
WORK="$RUNNER_TEMP/apolo-qemu-$VERSION"
mkdir -p "$WORK"
cd "$WORK"
curl --fail --location --retry 3 "https://download.qemu.org/$ARCHIVE" --output "$ARCHIVE"
tar -xJf "$ARCHIVE"
cd "qemu-$VERSION"
test "$(sed -n '1p' VERSION)" = "$VERSION"
mkdir build
cd build
../configure --target-list=aarch64-softmmu,x86_64-softmmu --enable-spice --disable-gtk --disable-sdl --disable-opengl --disable-docs --disable-tools --disable-guest-agent --disable-kvm --disable-xen --disable-werror
# QEMU 10.0.2 uses Meson; check the effective option, not legacy config-host.mak.
if ! ./pyvenv/bin/meson configure . | grep -Eq '^[[:space:]]*spice[[:space:]]+enabled([[:space:]]|$)'; then
  echo "ERROR: Meson does not report SPICE enabled." >&2
  ./pyvenv/bin/meson configure . | grep -i spice || true
  exit 1
fi
./pyvenv/bin/meson configure . | grep -E '^[[:space:]]*(spice|gtk|sdl|opengl)[[:space:]]'
echo "PASS: official QEMU $VERSION source configures with SPICE on Linux host."
echo "NOTE: this is a host configuration audit, NOT an Android ARM64 cross-build."
