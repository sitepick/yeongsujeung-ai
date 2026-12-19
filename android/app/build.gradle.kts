import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// 릴리즈 서명 정보는 저장소에 올리지 않는 android/key.properties에서 읽는다.
// (key.properties / *.jks 는 .gitignore에 등록되어 있다. 파일이 없으면 debug 키로 서명한다.)
val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties().apply {
    if (keystorePropertiesFile.exists()) {
        FileInputStream(keystorePropertiesFile).use { load(it) }
    }
}
val hasReleaseKeystore = keystorePropertiesFile.exists() &&
    listOf("storeFile", "storePassword", "keyAlias", "keyPassword").all {
        !keystoreProperties.getProperty(it).isNullOrBlank()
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

    signingConfigs {
        if (hasReleaseKeystore) {
            create("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        debug {
            // CI(github Actions)에서 고정 키스토어(android/key.properties)를 준비하면
            // debug APK 도 같은 키로 서명한다 → 이전에 설치한 앱 위에 덮어쓰기 업데이트가 가능해져
            // 기기 로컬 데이터(shared_preferences)가 유지된다.
            // 키스토어가 없으면(로컬 개발 기본) 기존처럼 debug 키로 서명한다.
            signingConfig = if (hasReleaseKeystore) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
        release {
            // key.properties(릴리즈 키스토어)가 준비되면 그 키로 서명하고,
            // 아직 없으면(현재 로컬·CI 기본 상태) debug 키로 서명해 빌드가 깨지지 않게 한다.
            signingConfig = if (hasReleaseKeystore) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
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
