import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Leave unconfigured builds on the existing OkeyX sign-in flow.
val gamesProjectId = providers.gradleProperty("OKEYX_GAMES_PROJECT_ID")
    .orElse(providers.environmentVariable("OKEYX_GAMES_PROJECT_ID")).orElse("").get().trim()
require(gamesProjectId.isEmpty() || gamesProjectId.matches(Regex("[1-9][0-9]+"))) {
    "OKEYX_GAMES_PROJECT_ID must be the numeric Play Games project ID"
}

val keystoreProps = Properties().apply {
    val f = rootProject.file("key.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}

android {
    buildFeatures { resValues = true }
    namespace = "com.senshilabs.okeyx_mobile"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = "28.2.13676358"
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // ABI seçimi derleme komutunda: --target-platform android-arm,android-arm64
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.senshilabs.okeyx_mobile"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = maxOf(flutter.minSdkVersion, 23)
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        resValue("string", "okeyx_games_id", gamesProjectId)
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        // key.properties yoksa (geliştirme) imzalama tanımlanmaz; yayın için docs/YAYIN_HAZIRLIK.md'ye bak.
        if (keystoreProps.getProperty("storeFile") != null) {
            create("release") {
                storeFile = rootProject.file(keystoreProps.getProperty("storeFile"))
                storePassword = keystoreProps.getProperty("storePassword")
                keyAlias = keystoreProps.getProperty("keyAlias")
                keyPassword = keystoreProps.getProperty("keyPassword")
            }
        }
    }

    // Yerel kütüphaneler APK içinde SIKIŞTIRILMIŞ dursun (indirme boyutu ~%40 küçülür;
    // kurulumda açılır). Uygulama içi güncelleme indirmesi bu sayede hızlanır.
    packaging {
        jniLibs {
            useLegacyPackaging = true
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = false
            isShrinkResources = false
            signingConfig = signingConfigs.findByName("release") ?: signingConfigs.getByName("debug")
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
    // Oyun kapalıyken bildirim denetimi (OkxNotifyWorker)
    implementation("androidx.work:work-runtime-ktx:2.9.1")
    implementation("androidx.core:core-ktx:1.13.1")
    // Play Integrity (yumuşak mod; yalnız risk bayrağı)
    implementation("com.google.android.play:integrity:1.4.0")
    implementation("com.google.android.gms:play-services-games-v2:21.0.0")
}
