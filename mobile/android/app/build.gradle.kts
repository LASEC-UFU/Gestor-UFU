plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "br.ufu.gestor.mobile"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "br.ufu.gestor.mobile"
        manifestPlaceholders["gestorAppLabel"] = "Gestor UFU Remoto"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = maxOf(24, flutter.minSdkVersion)
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    val releaseKeystore = System.getenv("GESTOR_ANDROID_RELEASE_KEYSTORE")
    if (!releaseKeystore.isNullOrBlank()) {
        signingConfigs.create("gestorRelease") {
            storeFile = file(releaseKeystore)
            storePassword = requireNotNull(System.getenv("ANDROID_RELEASE_STORE_PASSWORD"))
            keyAlias = requireNotNull(System.getenv("ANDROID_RELEASE_KEY_ALIAS"))
            keyPassword = requireNotNull(System.getenv("ANDROID_RELEASE_KEY_PASSWORD"))
        }
    }

    buildTypes {
        debug {
            // Optional side-by-side pilot; never replace an installed release
            // signed by another key or require deleting its data.
            if (System.getenv("GESTOR_REMOTE_PILOT") == "1") {
                applicationIdSuffix = ".qrpilot"
                manifestPlaceholders["gestorAppLabel"] = "Gestor UFU Remoto — Teste QR"
            }
        }
        release {
            signingConfig = signingConfigs.findByName("gestorRelease")
                ?: signingConfigs.getByName("debug")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    implementation("androidx.core:core:1.13.1")
    implementation(files("libs/yggtransport.aar"))
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.10.2")
}
