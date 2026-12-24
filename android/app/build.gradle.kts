import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Upload key for store builds. android/key.properties is git-ignored and
// holds storeFile, storePassword, keyAlias and keyPassword
// (https://docs.flutter.dev/deployment/android#sign-the-app).
val keystoreProperties = Properties().apply {
    val f = rootProject.file("key.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}
val hasUploadKey = keystoreProperties.getProperty("storeFile") != null

// The dev app installs next to the store one:
//   flutter build apk -P muevete.env=dev
val isDev = findProperty("muevete.env") == "dev"

android {
    namespace = "ec.mueveteuio.app"
    // flutter_local_notifications needs 37; Flutter's own default is still 36.
    compileSdk = maxOf(flutter.compileSdkVersion, 37)
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // Required by flutter_local_notifications.
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        applicationId = "ec.mueveteuio.app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        // Android 6.0+ (~99 % of active devices); required by geolocator.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        resValue("string", "app_name", "MuéveteUIO")
    }

    signingConfigs {
        if (hasUploadKey) {
            create("upload") {
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
            }
        }
    }

    buildFeatures { resValues = true }

    buildTypes {
        debug {
            applicationIdSuffix = ".dev"
            resValue("string", "app_name", "MuéveteUIO dev")
        }
        release {
            if (isDev) {
                applicationIdSuffix = ".dev"
                resValue("string", "app_name", "MuéveteUIO dev")
            }
            // Without android/key.properties the release falls back to the
            // debug key so `flutter run --release` keeps working locally;
            // Google Play rejects that build, which is the point.
            signingConfig = signingConfigs.getByName(if (hasUploadKey) "upload" else "debug")
            if (!hasUploadKey) {
                logger.warn("MuéveteUIO: android/key.properties not found, release is signed with the DEBUG key.")
            }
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
    // FileProvider, for the pictures the app shares.
    implementation("androidx.core:core:1.19.0")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
}
