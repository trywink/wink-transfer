import dev.trywink.transfer.WinkTransfer
import dev.trywink.transfer.WinkTransfer.Codec
import dev.trywink.transfer.WinkTransfer.Media
import java.io.File
import java.nio.file.Files

private inline fun <reified T : Throwable> expectFailure(block: () -> Unit) {
    val failure = runCatching { block() }.exceptionOrNull()
    check(failure is T) { "Expected ${T::class.java.name}, got $failure" }
}

private fun codecChecks(root: File) {
    val original = setOf(Codec.Original)
    val audio = ByteArray(30_000) { (it % 32).toByte() }
    val typed = Media.Audio(audio, codec = Codec.Brotli9)
    val packed = WinkTransfer.compress(typed, receiver = setOf(Codec.Brotli9))
    check(packed[5].toInt() == 3 && packed.size < audio.size)
    check(WinkTransfer.decompress(packed).main.contentEquals(audio))
    check(WinkTransfer.compress(Media.Audio(audio)).contentEquals(packed))
    check(WinkTransfer.compress(Media.Audio(audio), receiver = original)[5].toInt() == 0)
    check(WinkTransfer.compress(Media.Audio(audio, Codec.Original))[5].toInt() == 0)
    expectFailure<WinkTransfer.CodecUnavailable> { WinkTransfer.compress(typed, receiver = original) }
    expectFailure<WinkTransfer.CodecUnavailable> { WinkTransfer.compress(Media.Raw(audio), receiver = emptySet()) }
    expectFailure<WinkTransfer.CodecUnavailable> { WinkTransfer.compress(Media.Video(audio, null, Codec.Brotli9)) }
    expectFailure<WinkTransfer.NoGain> { WinkTransfer.compress(Media.Audio(byteArrayOf(1), Codec.Brotli9)) }
    val view = java.nio.ByteBuffer.allocateDirect(audio.size + 2)
    view.put(7).put(audio).put(8).position(1).limit(1 + audio.size)
    check(WinkTransfer.compress(Media.Audio(view, Codec.Brotli9)).contentEquals(packed))
    val borrowed = Media.Video(view, view.asReadOnlyBuffer(), Codec.Brotli9)
    val tracks = WinkTransfer.decompress(WinkTransfer.compress(borrowed))
    check(tracks.main.contentEquals(audio) && tracks.audio!!.contentEquals(audio))
    expectFailure<WinkTransfer.CodecUnavailable> { WinkTransfer.compress(borrowed, receiver = original) }
    check(view.position() == 1 && view.limit() == audio.size + 1)
    val input = File(root, "typed.m4a").apply { writeBytes(audio) }
    val output = File(root, "typed.wnkt")
    val file = Media.Audio(input, codec = Codec.Brotli9)
    expectFailure<WinkTransfer.CodecUnavailable> { WinkTransfer.compress(file, output, receiver = original) }
    check(!output.exists() && input.readBytes().contentEquals(audio))
    val packet = WinkTransfer.compress(file, output, receiver = setOf(Codec.Brotli9, Codec.Original))
    check(packet.file == output)
    val restored = WinkTransfer.restore(packet, File(root, "typed-restored"))
    check(restored is Media.Audio && restored.main.readBytes().contentEquals(audio))
    check(output.readBytes().contentEquals(packed))
    expectFailure<IllegalArgumentException> { WinkTransfer.compress(file, output) }
    check(output.readBytes().contentEquals(packed))
    println("Typed codec JNI checks passed")
}

private fun exactFileChecks(root: File) {
    val source = File(root, "fixture").apply { writeBytes(ByteArray(16_384) { 42 }) }
    val formats = listOf(Media.Jpeg(source), Media.Heic(source), Media.Webp(source),
        Media.Wav(source), Media.Mov(source))
    for ((index, media) in formats.withIndex()) {
        val rejected = File(root, "rejected-$index")
        expectFailure<WinkTransfer.CodecUnavailable> {
            WinkTransfer.compress(media, rejected, codec = Codec.WebPLossless)
        }
        expectFailure<WinkTransfer.CodecUnavailable> {
            WinkTransfer.compress(media, rejected, codec = Codec.Brotli9, receiver = setOf(Codec.Original))
        }
        check(!rejected.exists())
        for ((n, codec) in listOf(Codec.Auto, Codec.Original, Codec.Brotli9).withIndex()) {
            val output = File(root, "$index-$n.wnkt")
            val packet = if (codec == Codec.Auto) WinkTransfer.compress(media, output)
                else WinkTransfer.compress(media, output, codec = codec)
            val restored = WinkTransfer.restore(packet, File(root, "$index-$n-restored"))
            check(restored.javaClass == media.javaClass && restored.kind == 4 + index)
            check(restored.audio == null && restored.main.readBytes().contentEquals(source.readBytes()))
            if (codec == Codec.Brotli9) check(output.length() < source.length())
        }
    }
    println("Typed exact-file round trips passed")
}

private fun largeFileCheck(root: File) {
    // A synthetic WAV payload one byte past the single-packet threshold.
    val source = File(root, "large.wav")
    val block = ByteArray(64 * 1024) { 42 }
    source.outputStream().use { out ->
        repeat(1024) { out.write(block) }
        out.write(42)
    }
    check(source.length() == 67_108_865L)
    val packet = WinkTransfer.compress(Media.Wav(source), File(root, "large.wnkt"))
    val restored = WinkTransfer.restore(packet, File(root, "large-restored"))
    check(restored is Media.Wav && restored.audio == null && restored.main.length() == source.length())
    val buffer = ByteArray(block.size)
    restored.main.inputStream().use { input ->
        val stream = java.io.DataInputStream(input)
        repeat(1024) {
            stream.readFully(buffer)
            check(buffer.contentEquals(block))
        }
        check(stream.read() == 42 && stream.read() == -1)
    }
    val digest = java.security.MessageDigest.getInstance("SHA-256")
    packet.file.inputStream().use { input ->
        while (true) {
            val count = input.read(buffer)
            if (count < 0) break
            digest.update(buffer, 0, count)
        }
    }
    val hash = digest.digest().joinToString("") { "%02x".format(it) }
    println("WAV ${source.length()} bytes restored, packet ${packet.file.length()} bytes, SHA-256 $hash")
}

fun main() {
    val direct = java.nio.ByteBuffer.allocateDirect(6)
    direct.put(byteArrayOf(9, 1, 2, 3, 8, 7)).position(1).limit(4)
    val borrowed = WinkTransfer.decompress(WinkTransfer.compress(WinkTransfer.Media.Raw(direct)))
    check(borrowed.main.contentEquals(byteArrayOf(1, 2, 3)))
    check(borrowed is WinkTransfer.Media.Raw)
    val typed = WinkTransfer.Media.Video(byteArrayOf(42), byteArrayOf(12))
    check(WinkTransfer.decompress(WinkTransfer.compress(typed)).audio!!.contentEquals(byteArrayOf(12)))
    check(direct.position() == 1 && direct.limit() == 4)
    check(runCatching { WinkTransfer.compress(0, java.nio.ByteBuffer.allocate(1)) }.isFailure)
    val root = Files.createTempDirectory("wink-kotlin-").toFile()
    try {
        codecChecks(root)
        exactFileChecks(root)
        largeFileCheck(root)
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
