#include <jni.h>
#include <dlfcn.h>
#include <string>
#include <android/log.h>

namespace {
constexpr const char* kTag = "ApoloVM";
constexpr const char* kPinnedQemuVersion = "10.0.2";
const char* kCandidates[] = {
    "libqemu-system-aarch64.so",
    "libqemu-system-x86_64.so"
};
bool hasQemuLibrary() {
    for (const char* name : kCandidates) {
        void* handle = dlopen(name, RTLD_NOW | RTLD_LOCAL);
        if (handle != nullptr) {
            dlclose(handle);
            return true;
        }
    }
    return false;
}
}

extern "C" JNIEXPORT jstring JNICALL
Java_com_apolo_vm_NativeEngine_nativeProbe(JNIEnv* env, jclass) {
    const bool found = hasQemuLibrary();
    std::string status = std::string("QEMU alvo: ") + kPinnedQemuVersion + ". ";
    status += found
        ? "Biblioteca nativa QEMU encontrada; SPICE e inicialização ainda precisam de validação."
        : "Bibliotecas QEMU ARM64/x86_64 não estão no APK. Execução de VMs desabilitada.";
    __android_log_print(ANDROID_LOG_INFO, kTag, "%s", status.c_str());
    return env->NewStringUTF(status.c_str());
}

extern "C" JNIEXPORT jboolean JNICALL
Java_com_apolo_vm_NativeEngine_nativeCanStart(JNIEnv*, jclass) {
    // Deliberately fail closed: loading a QEMU .so alone does not prove that
    // the VM lifecycle, storage, display and SPICE client are ready.
    return JNI_FALSE;
}
