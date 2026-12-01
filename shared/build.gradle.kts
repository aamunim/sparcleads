// Shared rules used by the Android app and server-side tests: phone numbers,
// ID patterns, formulas and rule conditions. JVM target only for now (decisions D14).
import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    kotlin("multiplatform") version "2.4.21"
}

group = "com.sparcleads.atracker"
version = "0.1.0"

kotlin {
    jvm {
        compilerOptions {
            jvmTarget.set(JvmTarget.JVM_17)
        }
    }
    sourceSets {
        commonTest.dependencies {
            implementation(kotlin("test"))
        }
        jvmTest.dependencies {
            implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.13.0")
        }
    }
}

tasks.withType<JavaCompile>().configureEach {
    options.release.set(17)
}
