plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.example.fogdrop"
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
        // The public app's ID. It can't change once released: another ID is
        // another app. (The Kotlin package above keeps its old name.)
        applicationId = "com.conelab.fogdrop"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // The public release key comes only from the Release workflow's
    // environment (fogdrop-private#148). Without it, a release build is signed
    // with the debug key, so `flutter run --release` and other builds that sign
    // separately still work.
    val releaseKeystore = System.getenv("FOGDROP_RELEASE_KEYSTORE")
    signingConfigs {
        if (releaseKeystore != null) {
            create("release") {
                storeFile = file(releaseKeystore)
                storePassword = System.getenv("FOGDROP_RELEASE_KEYSTORE_PASSWORD")
                keyAlias = System.getenv("FOGDROP_RELEASE_KEY_ALIAS")
                keyPassword = System.getenv("FOGDROP_RELEASE_KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName(
                if (releaseKeystore != null) "release" else "debug",
            )
        }
    }
}

flutter {
    source = "../.."
}
