plugins {
    kotlin("jvm") version "2.2.20"
    application
}

repositories { mavenCentral() }

val nativeDir = file("../build")
dependencies { implementation(files(nativeDir.resolve("wink-transfer.jar"))) }
application { mainClass.set("MainKt") }
tasks.named<JavaExec>("run") {
    systemProperty("java.library.path", nativeDir.absolutePath)
}
