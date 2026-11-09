plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Signing. The release (upload) key, when the workflow provides it, signs both
// the Play Store bundle and the APK for direct installs. Until then the
// Mac's debug key (also from the workflow) is used, and on the Mac the usual
// debug key.
val uploadKeystore = System.getenv("HEXLANDS_UPLOAD_KEYSTORE")?.let { file(it) }?.takeIf { it.exists() }
val uploadPassword = System.getenv("HEXLANDS_UPLOAD_PASSWORD") ?: ""
val sharedKeystore = System.getenv("HEXLANDS_KEYSTORE")?.let { file(it) }?.takeIf { it.exists() }

// The Play Store build leaves out the self-updater's install permission:
// Play updates the app itself.
val playStore = System.getenv("HEXLANDS_STORE") == "play"

android {
    namespace = "com.hexlands.hexlands"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // The Play Store ID. Permanent once the app is published.
        applicationId = "no.sondre.holmstead"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        // The Bluetooth plugin needs Android 7 (API 24) or newer.
        minSdk = maxOf(24, flutter.minSdkVersion)
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (uploadKeystore != null) {
            create("upload") {
                storeFile = uploadKeystore
                storePassword = uploadPassword
                keyAlias = "upload"
                keyPassword = uploadPassword
            }
        }
        if (sharedKeystore != null) {
            create("shared") {
                storeFile = sharedKeystore
                storePassword = "android"
                keyAlias = "androiddebugkey"
                keyPassword = "android"
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName(
                when {
                    uploadKeystore != null -> "upload"
                    sharedKeystore != null -> "shared"
                    else -> "debug"
                },
            )
        }
    }

    if (playStore) {
        sourceSets.getByName("release").manifest.srcFile("src/playstore/AndroidManifest.xml")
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
    // FileProvider, for handing downloaded updates to the installer.
    implementation("androidx.core:core:1.13.1")
    // Google Play's in-app rating card.
    implementation("com.google.android.play:review:2.0.2")
}
