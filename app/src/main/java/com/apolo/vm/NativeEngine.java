package com.apolo.vm;

/** JNI boundary for the Android-native QEMU runtime. */
public final class NativeEngine {
    private static final boolean LOADED;
    static {
        boolean loaded;
        try { System.loadLibrary("apolo_engine"); loaded = true; }
        catch (UnsatisfiedLinkError error) { loaded = false; }
        LOADED = loaded;
    }
    private NativeEngine() {}
    public static boolean isLoaded() { return LOADED; }
    public static String probe() {
        if (!LOADED) return "Biblioteca JNI ausente. O motor QEMU ainda não foi empacotado.";
        return nativeProbe();
    }
    public static boolean canStart() {
        return LOADED && nativeCanStart();
    }
    private static native String nativeProbe();
    private static native boolean nativeCanStart();
}
