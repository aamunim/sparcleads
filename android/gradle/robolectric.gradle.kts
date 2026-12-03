// Screenshot tests (§1.34.9) run on Robolectric. Its Android jar comes through Gradle (cached, and
// the same repositories as every other dependency) instead of Robolectric's own download at test time.
// The version matches Robolectric 4.14.1 for SDK 34 (DefaultSdkProvider: "14", "10818077", i7).
val robolectricJars: Configuration = configurations.create("robolectricJars") { isTransitive = false }
dependencies { add("robolectricJars", "org.robolectric:android-all-instrumented:14-robolectric-10818077-i7") }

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
