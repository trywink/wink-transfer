import dev.trywink.transfer.WinkTransfer
import java.io.File
import java.nio.file.Files

fun main() {
    val direct = java.nio.ByteBuffer.allocateDirect(6)
    direct.put(byteArrayOf(9, 1, 2, 3, 8, 7)).position(1).limit(4)
    val borrowed = WinkTransfer.decompress(WinkTransfer.compress(WinkTransfer.Media.Raw(direct)))
    check(borrowed.main.contentEquals(byteArrayOf(1, 2, 3)))
    check(borrowed.asMedia() is WinkTransfer.Media.Raw)
    val typed = WinkTransfer.Media.Video(byteArrayOf(42), byteArrayOf(12))
    check(WinkTransfer.decompress(WinkTransfer.compress(typed)).asMedia().audio!!.contentEquals(byteArrayOf(12)))
    check(direct.position() == 1 && direct.limit() == 4)
    check(runCatching { WinkTransfer.compress(0, java.nio.ByteBuffer.allocate(1)) }.isFailure)
    val root = Files.createTempDirectory("wink-kotlin-").toFile()
    try {
        val input = File(root, "ñ 😀 source\n.bin").apply { writeBytes(ByteArray(10000) { 42 }) }
        val audio = File(root, "音声.bin").apply { writeBytes(byteArrayOf(1, 2, 3)) }
        for (kind in 0..3) {
            val packet = File(root, "packet-$kind")
            WinkTransfer.compress(kind, input, if (kind == 3) audio else null, packet)
            val output = File(root, "result-$kind")
            check(WinkTransfer.decompress(packet, output) == kind)
            check(File(output, "main").readBytes().contentEquals(input.readBytes()))
            if (kind == 3) check(File(output, "audio").readBytes().contentEquals(audio.readBytes()))
            check(runCatching { WinkTransfer.compress(kind, input, output = packet) }.isFailure)
            check(runCatching { WinkTransfer.decompress(packet, output) }.isFailure)
        }
        for (bad in listOf(File("relative"), File(root, "bad\u0000"), File(root, "bad\uD800"), File(root, "bad\uDC00"))) {
            check(runCatching { WinkTransfer.compress(0, bad, output = File(root, "unused")) }.isFailure)
        }
        val corrupt = File(root, "corrupt").apply { writeBytes(byteArrayOf(0)) }
        check(runCatching { WinkTransfer.decompress(corrupt, File(root, "bad-output")) }.isFailure)
        println("Kotlin JNI path smoke passed")
    } finally { root.deleteRecursively() }
}
