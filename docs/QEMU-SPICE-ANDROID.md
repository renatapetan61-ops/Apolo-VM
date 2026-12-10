# QEMU 10.0.2 + SPICE on Android ARM64

## Architecture

QEMU SPICE support is the server side. The Android app also needs a SPICE client that decodes display updates and forwards touch/keyboard events. Building QEMU with SPICE does not provide this Android UI client.

Official references:
- QEMU invocation and SPICE options: https://www.qemu.org/docs/master/system/invocation.html
- SPICE clients and aSPICE Android client: https://www.spice-space.org/download.html
- Android SPICE client source (aSPICE / remote-desktop-clients): https://github.com/iiordanov/remote-desktop-clients
- QEMU 10.0.2 source: https://download.qemu.org/qemu-10.0.2.tar.xz
- QEMU detached signature: https://download.qemu.org/qemu-10.0.2.tar.xz.sig
- Release announcement: https://lists.gnu.org/archive/html/qemu-devel/2025-05/msg06679.html

## Android ARM64 dependency baseline — verified in CI

Built with Android NDK 27.2.12479018, API 26, ABI `arm64-v8a`:

- Pixman 0.44.2
- GLib and required foundation dependencies
- SPICE Protocol
- OpenSSL 3.5.4, zlib 1.3.1, libjpeg-turbo 3.1.3
- SPICE Server 0.16.0

The SPICE Server Android patch replaces its POSIX named shared-memory allocation in `server/stat-file.c` with:
1. `ASharedMemory_create("ApoloSPICEStats", shm_size)`;
2. `mmap(..., PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0)`;
3. closing the descriptor after mapping, while the shared mapping remains valid.

The POSIX `shm_open`/`shm_unlink` implementation remains in the non-Android branch. Android links against `libandroid` (`-landroid`). The desktop `reds_stat` diagnostic is not used on Android because it enumerates `/dev/shm`; SPICE statistics are disabled in this mobile configuration.

Successful ARM64 build and artifacts:
- https://github.com/renatapetan61-ops/Apolo-VM/actions/runs/48588682474
- SPICE Server sysroot: https://github.com/renatapetan61-ops/Apolo-VM/actions/runs/48588682474/artifacts/16425722726
- GLib/Pixman/SPICE Protocol foundation: https://github.com/renatapetan61-ops/Apolo-VM/actions/runs/48588682474/artifacts/16425163847

This is a successful cross-compilation of the static SPICE Server library, not yet a running server or a complete Android app integration.

## Proven Android-native QEMU reference

The QubeVM project demonstrates a native Android integration model: QEMU is built as shared libraries for arm64-v8a with the Android NDK, Meson/Ninja, GLib, pixman, and Android compatibility shims. Its developer guide documents host ABI selection, guest target selection, and a JNI/native-library packaging layout:
- https://github.com/rhn-1k/QubeVM
- https://github.com/rhn-1k/QubeVM/blob/main/README.developers

Important limitation: QubeVM's current native build files explicitly leave SPICE disabled/TODO. Its QEMU Android port is therefore a useful build reference, not an already working QEMU+SPICE solution. The Apolo VM port must adapt the Android compatibility layer to the pinned 10.0.2 source and link the SPICE server dependency stack built above.

For the Android display client, aSPICE is a second concrete reference:
- https://github.com/iiordanov/remote-desktop-clients
- Its Android JNI build links spice-client-glib and contains Android SPICE display/input glue. Reuse/adaptation must preserve its license notices and dependency licenses.

## Pinned engine

QEMU version is pinned to **10.0.2**. Do not silently upgrade. Verify the detached signature using the official QEMU release signing key before extracting the source.

Initial guest targets:
- aarch64-softmmu
- x86_64-softmmu

Initial accelerator: TCG. Android ARM64 does not guarantee /dev/kvm access. Probe KVM at runtime and only expose it when the kernel and app policy allow it.

## Build strategy

Build for Android arm64-v8a using the Android NDK toolchain and a consistent API-level sysroot. The dependency baseline above is ready for the QEMU cross-build. Disable desktop GTK/SDL display backends; the app owns rendering through the Android SPICE client.

The actual Android QEMU build still needs an NDK cross file, QEMU-specific portability patches, shared-library link configuration, firmware packaging, and runtime tests.

## SPICE launch profile

Bind to loopback only and select an ephemeral port per VM. Never expose an unauthenticated SPICE listener on all network interfaces.

Representative x86 guest launch fragment after the engine is built:

~~~sh
qemu-system-x86_64 \
  -machine pc,accel=tcg -m 2048 -smp 2 \
  -drive file=guest.qcow2,if=virtio,format=qcow2 \
  -cdrom installer.iso -boot order=d \
  -vga qxl \
  -spice addr=127.0.0.1,port=5930,disable-ticketing=on
~~~

The no-ticket example is for loopback-only app sandbox use. Production should use an unpredictable per-session secret and TLS for connections crossing a device boundary. AArch64 guests need an appropriate virt machine and virtio devices, not the x86 PC machine profile.

## Android client

Evaluate and adapt the native libspice client and Android JNI display/input implementation used by aSPICE. spice-gtk is a GTK widget/library and cannot simply be embedded into a standard Android Activity. Put the client behind JNI and expose:
- connect/disconnect with loopback endpoint and session credential;
- display frames through an Android Surface/Texture;
- touch and Android key event forwarding;
- clipboard and audio as separately gated features.

Keep QEMU, SPICE client, and all third-party notices and licenses in the source and APK distribution.

## Android ABI and memory-page compatibility

Build the native payload for arm64-v8a first. Linker flags must support 16 KiB memory pages (for example, max-page-size=16384) where required by the Android device/runtime. Keep every native dependency on the same ABI and test loading from the app's private native-library directory.

## Device acceptance gates

1. QEMU reports exactly version 10.0.2 on Android ARM64.
2. Version and machine-help commands execute on device.
3. Boot an AArch64 Linux installer ISO through TCG.
4. Boot an x86_64 Linux installer ISO through TCG.
5. Connect the in-app SPICE client to a loopback-only QEMU server.
6. Verify refresh, touch, hardware keyboard, rotation, pause/resume, and clean shutdown.
7. Verify no orphaned QEMU process remains after force-stop.
8. Verify storage permissions, low-memory behavior, and thermal throttling.

Until all gates pass, VM profiles and ISO downloads are usable, but VM execution must remain visibly disabled.

## QEMU Android cross-build implementation (first ARM64 pass)

The build branch is `feature/qemu-10.0.2-android-arm64`. Its workflow uses the completed SPICE Server sysroot artifact from run `48588682474` (artifact `apolo-spice-server-android-arm64`, 80,978,774 bytes; valid until 2026-12-24), then builds the official pinned QEMU 10.0.2 source with NDK 27.2.12479018, Android API 26, and ABI `arm64-v8a`.

The requested guest targets are `aarch64-softmmu` and `x86_64-softmmu`; TCG and SPICE are explicitly enabled. Desktop display backends, KVM, Xen, and unrelated host integrations are disabled. The initial CI payload is two Android ARM64 system-emulation executables plus SHA-256 metadata. It is not yet the final app integration: QEMU's executable output must be launched under the app process through a controlled JNI/process lifecycle, while `libapolo_engine.so` remains the JNI bridge. Do not fabricate `libqemu-system-*.so` by renaming executable files.

The first cross-build is also the portability probe. Any Bionic/NDK compile or link failures must be fixed as explicit, version-pinned Android patches and rerun before packaging. SPICE is only accepted when QEMU's generated configuration confirms `CONFIG_SPICE=y`; TCG is only accepted when it confirms `CONFIG_TCG=y`. The artifact is not accepted as a working VM engine until on-device version/help, ARM64 boot, x86_64 boot, SPICE display/input and clean shutdown tests pass.
