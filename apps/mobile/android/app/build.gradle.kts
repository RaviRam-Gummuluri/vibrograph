import org.gradle.api.tasks.testing.Test

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val releaseSigning = mapOf(
    "storeFile" to System.getenv("VIBROGRAPH_KEYSTORE_PATH"),
    "storePassword" to System.getenv("VIBROGRAPH_STORE_PASSWORD"),
    "keyAlias" to System.getenv("VIBROGRAPH_KEY_ALIAS"),
    "keyPassword" to System.getenv("VIBROGRAPH_KEY_PASSWORD"),
)
val useReleaseSigning = releaseSigning.values.any { !it.isNullOrBlank() }
if (useReleaseSigning) {
    require(releaseSigning.values.all { !it.isNullOrBlank() }) {
        "All four VibroGraph release signing settings are required."
    }
}

android {
    namespace = "org.vibrograph.vibrograph"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_11.toString()
    }

    defaultConfig {
        applicationId = "org.vibrograph.vibrograph"
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    packaging {
        jniLibs.useLegacyPackaging = true
    }

    signingConfigs {
        if (useReleaseSigning) {
            create("production") {
                storeFile = file(requireNotNull(releaseSigning["storeFile"]))
                storePassword = releaseSigning["storePassword"]
                keyAlias = releaseSigning["keyAlias"]
                keyPassword = releaseSigning["keyPassword"]
                require(requireNotNull(storeFile).isFile) { "Release keystore file is missing." }
            }
        }
    }

    buildTypes {
        release {
            // Local and CI preview builds use the debug certificate.
            signingConfig = signingConfigs.getByName(if (useReleaseSigning) "production" else "debug")
        }
    }
}

dependencies {
    testImplementation("junit:junit:4.13.2")
}

tasks.withType<Test>().configureEach {
    maxHeapSize = "256m"
    maxParallelForks = 1
}

flutter {
    source = "../.."
}
