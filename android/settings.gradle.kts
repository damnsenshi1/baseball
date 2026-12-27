pluginManagement {
    val flutterSdkPath =
        run {
            val properties = java.util.Properties()
            val localProperties = file("local.properties")
            require(localProperties.exists()) {
                "android/local.properties bulunamadı. Proje kökünde `flutter pub get` çalıştır."
            }
            localProperties.inputStream().use { properties.load(it) }
            val sdk = properties.getProperty("flutter.sdk")
            require(!sdk.isNullOrBlank()) {
                "flutter.sdk android/local.properties içinde tanımlı değil. `flutter pub get` çalıştır."
            }
            sdk
        }

    includeBuild("$flutterSdkPath/packages/flutter_tools/gradle")

    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

plugins {
    id("dev.flutter.flutter-plugin-loader") version "1.0.0"
    id("com.android.application") version "8.13.2" apply false
    id("org.jetbrains.kotlin.android") version "2.3.0" apply false
    id("com.google.gms.google-services") version "4.5.0" apply false
}

include(":app")
