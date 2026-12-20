plugins {
    kotlin("jvm") version "2.2.20"
}

repositories { mavenCentral() }

val nativeDir = file("../build")
val releaseJar = providers.gradleProperty("winkJar").orNull
dependencies {
    testImplementation(kotlin("test"))
    testImplementation(files(releaseJar ?: nativeDir.resolve("wink-transfer.jar")))
}
tasks.test {
    if (releaseJar == null) systemProperty("java.library.path", nativeDir.absolutePath)
}
