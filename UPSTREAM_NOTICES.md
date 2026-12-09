# Upstream and third-party references

Apolo VM is an independent Android VM application developed in the Apolo-VM repository.

## DroidDesk

- Project: https://github.com/orailnoor/DroidDesk
- License: GNU GPL-3.0
- Role: Android application structure and UX reference.
- No DroidDesk implementation files have been copied into this initial foundation. If code is later adapted, preserve its copyright notices and comply with GPL-3.0.

## QubeVM

- Project: https://github.com/rhn-1k/QubeVM
- License: GNU GPL-3.0
- Role: reference for building QEMU as Android ARM64 native shared libraries using the NDK and Android compatibility shims.
- Its current native build explicitly leaves SPICE disabled/TODO; it is not a ready-made SPICE-enabled engine.

## aSPICE / remote-desktop-clients

- Project: https://github.com/iiordanov/remote-desktop-clients
- Role: Android SPICE client and JNI display/input integration reference.
- Any future source adaptation must retain upstream license and copyright notices and include all dependency notices.

## QEMU

- Official source: https://download.qemu.org/qemu-10.0.2.tar.xz
- QEMU is licensed under GNU GPL-2.0-or-later; preserve the license and source-offer requirements for distributed builds.

Third-party libraries retain their own licenses. A complete generated third-party inventory is required before publishing a release APK.
## Android native dependency builds

The Android ARM64 build pipeline now includes reproducible cross-build scripts for Pixman, libffi, PCRE2, GLib and SPICE Protocol. These artifacts are intermediate dependency outputs, not a runnable QEMU engine. SPICE Server and the Android SPICE client remain separate build targets and must be validated before VM launch is enabled.
