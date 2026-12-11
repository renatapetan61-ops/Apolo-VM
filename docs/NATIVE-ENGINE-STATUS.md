# Native engine integration status

## Android JNI bridge (stage 1)

The app builds a small ARM64 JNI library named `libapolo_engine.so`. It probes for the QEMU shared-library names used by Android QEMU builds:
- `libqemu-system-aarch64.so`
- `libqemu-system-x86_64.so`

This is a capability probe only. It is not QEMU and does not start a VM. The runtime intentionally returns `canStart=false` until QEMU 10.0.2, storage lifecycle, and the in-app SPICE client are integrated and tested.

## Verified Android ARM64 dependency builds

The following cross-builds have completed successfully using NDK 27.2.12479018, Android API 26, ABI `arm64-v8a`:

- Pixman 0.44.2 (static library).
- GLib and its build dependencies.
- SPICE Protocol headers.
- OpenSSL 3.5.4, zlib 1.3.1, and libjpeg-turbo 3.1.3 (static libraries).
- SPICE Server 0.16.0 (static library).

SPICE Server's `server/stat-file.c` now uses Android `ASharedMemory_create()` and maps its returned file descriptor with `mmap(..., MAP_SHARED, ...)`. The POSIX `shm_open`/`shm_unlink` path remains for non-Android builds. Android linking includes `-landroid`. The desktop `reds_stat` utility is stubbed on Android because it scans `/dev/shm`; SPICE statistics are disabled in this mobile build.

Successful CI run:
- Run: https://github.com/renatapetan61-ops/Apolo-VM/actions/runs/48588682474
- Commit: `98715fee246bb38853526c38241bbe369dcbc585`
- SPICE Server sysroot artifact: https://github.com/renatapetan61-ops/Apolo-VM/actions/runs/48588682474/artifacts/16425722726
- GLib/Pixman/SPICE Protocol foundation artifact: https://github.com/renatapetan61-ops/Apolo-VM/actions/runs/48588682474/artifacts/16425163847

The artifacts are CI outputs, not yet packaged into the app. The successful build proves the Android ARM64 SPICE Server static library compiles; it does not prove a running QEMU+SPICE session on device.

## Upstream Android build findings

The QubeVM Android build guide provides a practical NDK build layout and Makefile-based toolchain setup. Its current config uses NDK r30, ARM64 host ABI, and guest target backends selected through `BUILD_GUEST`.

Critical finding: QubeVM's checked-in `android-qemu-config.mak` explicitly sets `SPICE = --disable-spice`; the `--enable-spice` line is commented out, and the SPICE include/library variables are also commented. Therefore copying that build as-is would NOT satisfy Apolo VM's SPICE requirement.

## Required next stage

1. Cross-build QEMU 10.0.2 for Android ARM64 with `aarch64-softmmu,x86_64-softmmu`, TCG, and SPICE enabled.
2. Apply and validate Android portability patches, including 16 KiB page alignment and dynamic-library packaging.
3. Adapt/build the Android SPICE client using aSPICE as a reference, preserving all license notices.
4. Integrate QEMU, SPICE Server, client JNI, firmware/ROM files, and the app lifecycle.
5. Add device tests for version output, machine help, ARM guest boot, x86 guest boot, SPICE display, touch/key input, pause, and shutdown.

No release may claim VM execution until all device acceptance tests pass.
 
## QEMU 10.0.2 Android ARM64 cross-build — implementation in progress

A dedicated branch `feature/qemu-10.0.2-android-arm64` now contains:
- `scripts/build-android-qemu.sh`: consumes the SPICE Server Android ARM64 sysroot, configures the pinned QEMU 10.0.2 source for `aarch64-softmmu,x86_64-softmmu`, TCG and SPICE, and checks the resulting ELF architecture.
- `.github/workflows/qemu-android-arm64.yml`: downloads the non-expired SPICE sysroot from dependency workflow run `48588682474`, cross-builds with NDK `27.2.12479018` / API 26, and uploads the native payload.

The workflow intentionally emits Android ARM64 QEMU system executables (`qemu-system-aarch64` and `qemu-system-x86_64`) plus build metadata. It does **not** claim that QEMU itself is a pair of shared objects named `libqemu-system-*.so`; the existing `libapolo_engine.so` is the app's JNI bridge. The JNI launch/lifecycle integration and any required Android portability patches remain gated on the first cross-build result. The existing capability probe must continue returning `canStart=false` until runtime tests pass.

The source branch is not yet merged, and no Android QEMU binary has been verified at this point.
