plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.sitepick.receipt_ai"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.sitepick.receipt_ai"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        // google_mobile_ads(AdMob)는 Android API 24 이상을 요구한다.
        minSdk = maxOf(flutter.minSdkVersion, 24)
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        // AdMob App ID 기본값: Google 공식 Android 테스트 App ID.
        // debug / profile 빌드는 이 값을 쓰고(부정 클릭·AdMob 계정 정지 방지),
        // release 빌드에서만 아래 buildTypes.release에서 실제 App ID로 덮어쓴다.
        manifestPlaceholders["admobApplicationId"] = "ca-app-pub-3940256099942544~3347511713"
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            // 릴리즈 빌드(Play Store 배포용)에서만 실제 AdMob App ID를 사용한다.
            manifestPlaceholders["admobApplicationId"] = "ca-app-pub-1498809733418152~6210097693"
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
    // google_mlkit_text_recognition은 Android에서 기본으로 라틴 문자만 포함하므로
    // 한국어 OCR(TextRecognitionScript.korean)에 필요한 모델을 함께 넣는다.
    implementation("com.google.mlkit:text-recognition-korean:16.0.1")
}
