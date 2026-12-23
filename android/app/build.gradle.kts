plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val visionBuild = System.getenv("VIBROGRAPH_VISION") == "true"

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
        minSdk = if (visionBuild) 26 else 24
        if (visionBuild) {
            applicationIdSuffix = ".vision"
        }
        manifestPlaceholders["vibrographLabel"] =
            if (visionBuild) "VibroGraph Vision" else "VibroGraph"
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    packaging {
        jniLibs.useLegacyPackaging = true
    }

    if (visionBuild) {
        sourceSets.getByName("main").java.srcDir("src/vision/kotlin")
        sourceSets.getByName("release").manifest.srcFile("src/vision/AndroidManifest.xml")
        sourceSets.getByName("debug").manifest.srcFile("src/vision/AndroidManifest.xml")
    } else {
        sourceSets.getByName("main").java.srcDir("src/lean/kotlin")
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
            if (visionBuild) {
                ndk.abiFilters.clear()
                ndk.abiFilters.add("arm64-v8a")
            }
            // Local and CI preview builds use the debug certificate.
            signingConfig = signingConfigs.getByName(if (useReleaseSigning) "production" else "debug")
            proguardFiles("proguard-rules.pro")
        }
    }
}

dependencies {
    testImplementation("junit:junit:4.13.2")
    if (visionBuild) implementation("com.google.ai.edge.litertlm:litertlm-android:0.16.1")
}

flutter {
    source = "../.."
}
