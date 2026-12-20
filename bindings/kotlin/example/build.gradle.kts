plugins {
    kotlin("jvm") version "2.2.20"
}

val localJar = providers.gradleProperty("winkJar").orNull
repositories {
    mavenCentral()
    if (localJar == null) {
        ivy {
            url = uri("https://github.com/trywink/wink-transfer/releases/download/")
            patternLayout { artifact("[revision]/[artifact]-[revision]-[classifier].[ext]") }
            metadataSources { artifact() }
            content { includeModule("dev.trywink", "wink-transfer") }
        }
    }
}

dependencies {
    testImplementation(kotlin("test"))
    if (localJar != null) {
        testImplementation(files(localJar))
    } else {
        val version = providers.gradleProperty("winkVersion").orNull
            ?: error("Set -PwinkVersion to a release version or -PwinkJar to a downloaded JAR")
        val os = when (System.getProperty("os.name")) {
            "Mac OS X" -> "macos"
            "Linux" -> "linux"
            else -> error("Use macOS or Linux")
        }
        val arch = when (System.getProperty("os.arch")) {
            "aarch64", "arm64" -> "arm64"
            "amd64", "x86_64" -> "x86_64"
            else -> error("Use an ARM64 or x86_64 JVM")
        }
        testImplementation("dev.trywink:wink-transfer:$version:$os-$arch@jar")
    }
}
