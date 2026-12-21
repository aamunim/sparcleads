import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.android)
    alias(libs.plugins.kotlin.compose)
}

android {
    namespace = "com.sparcleads.atracker"
    compileSdk = 36

    defaultConfig {
        // Decisions D13: can change only before the first Play upload.
        applicationId = "com.sparcleads.admissiontracker"
        minSdk = 26
        targetSdk = 36
        // android-release.yml passes -PversionCode=<1000 + run number> and -PversionName=<tag> (§0.12.1).
        versionCode = (findProperty("versionCode") as String?)?.toInt() ?: 1
        versionName = (findProperty("versionName") as String?) ?: "0.1.0-dev"
        // The web domain of invite links (https://<host>/join/<token>), per environment.
        manifestPlaceholders["appLinkHost"] = providers.gradleProperty("appLinkHost").getOrElse("join.invalid")
        // the same web domain serves the public pages (/i/<slug>/…), e.g. the lottery and merit results
        buildConfigField("String", "WEB_HOST", "\"${providers.gradleProperty("appLinkHost").getOrElse("")}\"")
        // Firebase project of this environment (not secret; restrict the API key to the app in Google Cloud).
        // Empty values: push is off and notices still reach the inbox (D26).
        listOf("firebaseApiKey", "firebaseAppId", "firebaseProjectId", "firebaseSenderId").forEach { key ->
            buildConfigField("String", key.uppercase(), "\"${providers.gradleProperty(key).getOrElse("")}\"")
        }
    }

    // The keystore exists only inside the release job ($RUNNER_TEMP), never in the repository.
    val keystorePath = System.getenv("ANDROID_KEYSTORE_PATH")
    signingConfigs {
        if (keystorePath != null) {
            create("release") {
                storeFile = file(keystorePath)
                storePassword = System.getenv("ANDROID_KEYSTORE_PASSWORD")
                keyAlias = System.getenv("ANDROID_KEY_ALIAS")
                keyPassword = System.getenv("ANDROID_KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            if (keystorePath != null) signingConfig = signingConfigs.getByName("release")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    testOptions {
        unitTests {
            // screenshot tests (§1.34.9): Robolectric draws the screens, Roborazzi saves PNGs
            isIncludeAndroidResources = true
            all {
                it.systemProperty("roborazzi.test.record", "true")
                it.maxHeapSize = "2g"
            }
        }
    }

    buildFeatures {
        compose = true
        buildConfig = true
    }

    lint {
        abortOnError = true
        warningsAsErrors = false
        checkDependencies = true
        sarifReport = true
    }
}

kotlin {
    compilerOptions {
        jvmTarget.set(JvmTarget.JVM_17)
    }
}

dependencies {
    implementation(project(":core-model"))
    implementation(libs.androidx.core.splashscreen)
    implementation(project(":core-ui"))
    implementation(project(":core-i18n"))
    implementation(project(":core-data"))
    implementation(project(":feature-auth"))
    implementation(project(":feature-notifications"))
    implementation(project(":feature-leads"))
    implementation(platform(libs.firebase.bom))
    implementation(libs.firebase.messaging)
    implementation(libs.androidx.work.runtime.ktx)
    implementation(libs.kotlinx.coroutines.android)
    implementation(libs.androidx.core.ktx)
    implementation(libs.androidx.activity.compose)
    // fingerprint unlock for the app lock (D263); BiometricPrompt needs a FragmentActivity
    implementation(libs.androidx.biometric)
    implementation(libs.androidx.fragment.ktx)
    // installs the start-up profiles Compose ships, so first screens draw faster on every install (D223)
    implementation(libs.androidx.profileinstaller)
    implementation(libs.androidx.lifecycle.runtime.ktx)
    implementation(libs.androidx.lifecycle.viewmodel.compose)
    implementation(libs.androidx.lifecycle.runtime.compose)
    testImplementation(libs.junit)
    testImplementation(libs.robolectric)
    testImplementation(libs.roborazzi)
    testImplementation(libs.roborazzi.compose)
    testImplementation(libs.compose.ui.test.junit4)
    debugImplementation(libs.compose.ui.test.manifest)
}

apply(from = rootProject.file("gradle/robolectric.gradle.kts"))
