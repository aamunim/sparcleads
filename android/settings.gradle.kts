pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        mavenCentral()
    }
}

rootProject.name = "admission-tracker"

// Shared rules (phone numbers, ID patterns, formulas) live in their own build so
// they can be tested without the Android SDK (decisions D14).
includeBuild("../shared")

include(":app")
include(":core-model")
include(":core-ui")
include(":core-i18n")
include(":core-data")
include(":feature-auth")
include(":feature-notifications")
include(":feature-leads")
// Added with the step that needs them:
// feature-calls (Stage 2), feature-admission (Stage 3), feature-reports (Stage 4),
// feature-messaging (Stage 5), feature-settings.
