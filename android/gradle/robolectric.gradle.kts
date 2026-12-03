// Screenshot tests (§1.34.9) run on Robolectric. Its Android jar comes through Gradle (cached, and
// the same repositories as every other dependency) instead of Robolectric's own download at test time.
// The version matches Robolectric 4.14.1 for SDK 34 (DefaultSdkProvider: "14", "10818077", i7).
val robolectricJars: Configuration = configurations.create("robolectricJars") { isTransitive = false }
dependencies {
    // Robolectric also loads the newest SDK it knows (35) while setting up, so both jars are needed.
    add("robolectricJars", "org.robolectric:android-all-instrumented:14-robolectric-10818077-i7")
    add("robolectricJars", "org.robolectric:android-all-instrumented:15-robolectric-12650502-i7")
}

val jarsDir = layout.buildDirectory.dir("robolectric-jars")
val copyRobolectricJars = tasks.register<Copy>("copyRobolectricJars") {
    from(robolectricJars)
    into(jarsDir)
}

tasks.withType<Test>().configureEach {
    dependsOn(copyRobolectricJars)
    systemProperty("robolectric.offline", "true")
    systemProperty("robolectric.dependency.dir", jarsDir.get().asFile.absolutePath)
}

// Show why a screenshot test failed (Robolectric names the missing file on stderr).
tasks.withType<Test>().configureEach {
    testLogging {
        exceptionFormat = org.gradle.api.tasks.testing.logging.TestExceptionFormat.FULL
        showStandardStreams = true
    }
    doFirst { println("robolectric jars: " + (jarsDir.get().asFile.listFiles()?.joinToString { it.name } ?: "none")) }
}
