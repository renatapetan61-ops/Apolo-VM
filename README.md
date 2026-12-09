# Apolo VM

Apolo VM is an Android virtual-machine manager designed around QEMU, with a built-in ISO catalog and a SPICE display client integration.

> **Development status:** foundation stage. The Android application, VM configuration model, official ISO download flow, and native-engine integration boundary are being built in stages. A VM is not considered runnable until the QEMU 10.0.2 Android ARM64 build and the SPICE client have passed device-level tests.

## Project direction

- Android ARM64 first; no root required for the app process.
- QEMU **10.0.2** pinned as the requested engine version.
- Guest targets planned: x86_64 and AArch64, using TCG unless a supported host accelerator is detected.
- SPICE server enabled in QEMU; a separate Android SPICE client renders the guest display and forwards touch/keyboard input.
- VM profiles: CPU, RAM, disk image, boot ISO, firmware, network and display.
- ISO catalog entries link directly to official distribution download endpoints; downloads are managed by Android DownloadManager.
- VM disks and downloaded ISOs remain in app-managed storage unless the user explicitly exports them.

## Important technical distinction

DroidDesk primarily provides a Linux userspace/desktop on Android. Apolo VM is a different product: it runs a guest machine through QEMU system emulation. The project uses DroidDesk as an architectural and Android-integration reference, not as a substitute for QEMU.

QEMU's SPICE support is the **server** side. The Android application must also include a SPICE **client** implementation. The initial integration target is a native libspice client behind a JNI boundary; GTK-based spice-gtk is not assumed to be directly usable as an Android view.

## Build

Open this repository in Android Studio or build with Gradle:

```bash
gradle :app:assembleDebug
```

The GitHub Actions workflow builds the Android debug APK on pushes and pull requests.

## QEMU / SPICE engineering notes

See [docs/QEMU-SPICE-ANDROID.md](docs/QEMU-SPICE-ANDROID.md) for the pinned source, build strategy, process model, security constraints, and acceptance tests.

## Licensing

The app foundation is an independent implementation. Any code later copied or adapted from DroidDesk must retain its GPL-3.0 notices and the resulting derivative distribution must comply with GPL-3.0. Third-party QEMU and SPICE components retain their own licenses and notices.
