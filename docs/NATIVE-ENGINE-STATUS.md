# Native engine integration status

## Android JNI bridge (stage 1)

The app now builds a small ARM64 JNI library named `libapolo_engine.so`. It probes for the QEMU shared-library names used by the QubeVM Android build:
- `libqemu-system-aarch64.so`
- `libqemu-system-x86_64.so`

This is a capability probe only. It is not QEMU and does not start a VM. The runtime intentionally returns `canStart=false` until the QEMU 10.0.2 Android port, storage lifecycle, and in-app SPICE client are built and tested.

## Upstream Android build findings

The QubeVM Android build guide provides a practical NDK build layout and Makefile-based toolchain setup. Its current config uses NDK r30, ARM64 host ABI, and guest target backends selected through `BUILD_GUEST`.

Critical finding: QubeVM's checked-in `android-qemu-config.mak` explicitly sets `SPICE = --disable-spice`; the `--enable-spice` line is commented out, and the SPICE include/library variables are also commented. Therefore copying that build as-is would NOT satisfy Apolo VM's SPICE requirement.

QubeVM's QEMU link Makefile also marks the SPICE library as unused. Apolo must build a compatible SPICE server dependency stack for Android, wire its headers and libraries into the QEMU configure/link steps, and validate the Android portability patch against the exact QEMU 10.0.2 source.

References:
- https://github.com/rhn-1k/QubeVM/blob/main/README.developers
- https://github.com/rhn-1k/QubeVM/blob/main/qube-android-lib/src/main/jni/android-config/android-qemu-config.mak
- https://github.com/rhn-1k/QubeVM/blob/main/qube-android-lib/src/main/jni/android-qemu-build.mak
- https://download.qemu.org/qemu-10.0.2.tar.xz
- https://download.qemu.org/qemu-10.0.2.tar.xz.sig

## Required next stage

1. Create and maintain an Apolo-specific Android compatibility patch for QEMU 10.0.2.
2. Cross-build GLib, pixman, zlib, spice-protocol, spice-server and their required dependencies for arm64-v8a.
3. Configure QEMU 10.0.2 for `aarch64-softmmu,x86_64-softmmu`, TCG, no desktop GTK/SDL, and SPICE server support.
4. Link QEMU as Android-loadable shared libraries and package required firmware/ROM files.
5. Build/adapt the Android SPICE client JNI library separately.
6. Add device tests for version output, machine help, ARM guest boot, x86 guest boot, SPICE display, touch/key input, pause and shutdown.

No release may claim VM execution until all device acceptance tests pass.
