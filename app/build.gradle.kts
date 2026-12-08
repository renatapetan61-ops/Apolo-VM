plugins { id("com.android.application") }
android {
    namespace = "com.apolo.vm"
    compileSdk = 35
    defaultConfig {
        applicationId = "com.apolo.vm"
        minSdk = 26
        targetSdk = 35
        versionCode = 1
        versionName = "0.1.0"
        ndk { abiFilters += listOf("arm64-v8a") }
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}
