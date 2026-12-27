plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "dev.retrodecktv.app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        applicationId = "dev.retrodecktv.stable"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Never package locally installed third-party cores or private test assets.
    sourceSets["main"].jniLibs.setSrcDirs(listOf("src/main/bridgeLibs"))
    sourceSets["main"].assets.setSrcDirs(listOf("src/main/publicAssets"))
    signingConfigs {
        create("distribution") {
            storeFile = System.getenv("RETRO_STORE")?.let { file(it) }
            storePassword = System.getenv("RETRO_PASS")
            keyPassword = System.getenv("RETRO_PASS")
            keyAlias = "retrodeck"
        }
    }
    buildTypes {
        debug { applicationIdSuffix = ".debug" }
        getByName("release") {
            signingConfig = signingConfigs.getByName("distribution")
        }
    }
}

flutter {
    source = "../.."
}
