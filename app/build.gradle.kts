plugins { id("com.android.application") }
android {
    namespace = "com.apolo.vm"
    compileSdk = 35
    defaultConfig {
        applicationId = "com.apolo.vm"
        minSdk = 26
        targetSdk = 35
        versionCode = 1
        versionName = "0.1.1"\n        ndkVersion = "27.2.12479018"
        ndk { abiFilters += listOf("arm64-v8a") }
    }
    externalNativeBuild {\n        cmake {\n            path = file("src/main/cpp/CMakeLists.txt")\n            version = "3.22.1"\n        }\n    }\n    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}
