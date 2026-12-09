#!/usr/bin/env bash
set -euo pipefail
VERSION="10.0.2"
ARCHIVE="qemu-${VERSION}.tar.xz"
URL="https://download.qemu.org/${ARCHIVE}"
WORK="${RUNNER_TEMP:-/tmp}/apolo-qemu-${VERSION}"
mkdir -p "$WORK"
cd "$WORK"
curl --fail --location --retry 3 "$URL" --output "$ARCHIVE"
tar -xJf "$ARCHIVE"
cd "qemu-${VERSION}"
test "$(sed -n '1p' VERSION)" = "$VERSION"
mkdir build
cd build
../configure \
  --target-list=aarch64-softmmu,x86_64-softmmu \
  --enable-spice \
  --disable-gtk \
  --disable-sdl \
  --disable-opengl \
  --disable-docs \
  --disable-tools \
  --disable-guest-agent \
  --disable-kvm \
  --disable-xen \
  --disable-werror
if ! grep -Eq '^CONFIG_SPICE=y$' config-host.mak; then
  echo "ERROR: QEMU configure did not enable SPICE server support." >&2
  exit 1
fi
grep -E '^(CONFIG_SPICE|CONFIG_PIXMAN|CONFIG_GLIB|CONFIG_SLIRP)=' config-host.mak || true
echo "PASS: official QEMU ${VERSION} source configures with SPICE on Linux host."
echo "NOTE: this is a host configuration audit, NOT an Android ARM64 cross-build."
