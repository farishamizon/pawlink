import java.util.Base64
import java.util.Properties

plugins {
    id("com.android.application")
    id("com.google.gms.google-services") apply false
    id("dev.flutter.flutter-gradle-plugin")
}

val pawlinkDefines = providers.gradleProperty("dart-defines").orNull
    .orEmpty().split(",").filter { it.isNotEmpty() }
    .map { String(Base64.getDecoder().decode(it), Charsets.UTF_8) }

val useFirebaseEmulators = pawlinkDefines.lastOrNull {
    it.startsWith("USE_FIREBASE_EMULATORS=")
} == "USE_FIREBASE_EMULATORS=true"

val useStagingFirebase = pawlinkDefines.lastOrNull {
    it.startsWith("USE_STAGING_FIREBASE=")
} == "USE_STAGING_FIREBASE=true"

require(!useFirebaseEmulators || !useStagingFirebase) {
    "Choose a single PawLink environment."
}

if (!useFirebaseEmulators && !useStagingFirebase) {
    apply(plugin = "com.google.gms.google-services")
}

val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties()

if (keystorePropertiesFile.exists()) {
    keystorePropertiesFile.inputStream().use {
        keystoreProperties.load(it)
    }
}

android {
    namespace = "my.pawlink.app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "my.pawlink.app"

        if (useFirebaseEmulators) {
            applicationIdSuffix = ".local"
        }

        if (useStagingFirebase) {
            applicationIdSuffix = ".staging"
        }

        manifestPlaceholders["pawlinkLabel"] =
            if (useStagingFirebase) "PawLink Staging" else "PawLink"

        manifestPlaceholders["pawlinkCleartext"] =
            useFirebaseEmulators.toString()

        manifestPlaceholders["pawlinkMessagingAutoInit"] =
            (!useFirebaseEmulators && !useStagingFirebase).toString()

        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (!useFirebaseEmulators && !useStagingFirebase) {
            create("release") {
                storeType = "PKCS12"
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storePassword = keystoreProperties.getProperty("storePassword")
                storeFile = keystoreProperties.getProperty("storeFile")
                    ?.let { file(it) }
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (useFirebaseEmulators || useStagingFirebase) {
                signingConfigs.getByName("debug")
            } else {
                signingConfigs.getByName("release")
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
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}