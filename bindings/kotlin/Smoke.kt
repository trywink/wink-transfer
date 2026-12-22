import dev.trywink.transfer.WinkTransfer
import dev.trywink.transfer.WinkTransfer.Codec
import dev.trywink.transfer.WinkTransfer.Media
import dev.trywink.transfer.WinkTransfer.ReceiverCodec
import java.io.File
import java.nio.file.Files

private inline fun <reified T : Throwable> expectFailure(block: () -> Unit) {
    val failure = runCatching { block() }.exceptionOrNull()
    check(failure is T) { "Expected ${T::class.java.name}, got $failure" }
}

private fun codecChecks(root: File) {
    val original = setOf(ReceiverCodec.Uncompressed)
    val audio = ByteArray(30_000) { (it % 32).toByte() }
    val input = File(root, "typed.m4a").apply { writeBytes(audio) }
    val output = File(root, "typed.wnkt")
    val file = Media.Audio(input)
    expectFailure<WinkTransfer.CodecUnavailable> {
        WinkTransfer.compress(file, output, codec = Codec.Brotli9, receiver = original)
    }
    expectFailure<WinkTransfer.CodecUnavailable> { WinkTransfer.compress(file, output, receiver = emptySet()) }
    expectFailure<WinkTransfer.CodecUnavailable> { WinkTransfer.compress(Media.Video(input), output, Codec.Brotli9) }
    val tiny = File(root, "tiny.m4a").apply { writeBytes(byteArrayOf(1)) }
    expectFailure<WinkTransfer.NoGain> { WinkTransfer.compress(Media.Audio(tiny), output, Codec.Brotli9) }
    check(!output.exists() && input.readBytes().contentEquals(audio))
    val packet = WinkTransfer.compress(file, output, Codec.Brotli9, setOf(ReceiverCodec.Brotli9, ReceiverCodec.Uncompressed))
    check(packet.file == output && output.length() < input.length())
    val restored = WinkTransfer.restore(packet, File(root, "typed-restored"))
    check(restored is Media.Audio && restored.main.readBytes().contentEquals(audio))
    val packed = output.readBytes()
    check(WinkTransfer.compress(file, File(root, "auto")).file.readBytes().contentEquals(packed))
    val originalOnly = WinkTransfer.compress(file, File(root, "original"), receiver = original)
    val explicit = WinkTransfer.compress(file, File(root, "explicit"), codec = Codec.Uncompressed)
    check(originalOnly.file.readBytes().contentEquals(explicit.file.readBytes()))
    val duplicate = runCatching { WinkTransfer.compress(file, output) }.exceptionOrNull()
    check(duplicate is WinkTransfer.TransferFailed && duplicate.reason == WinkTransfer.Failure.OutputExists)
    check(output.readBytes().contentEquals(packed))
    for (codec in listOf(Codec.Default, Codec.Brotli9)) {
        val raw = WinkTransfer.compress(Media.Raw(input), File(root, "raw-$codec"), codec)
        check(raw.file.readBytes()[5].toInt() == 3)
        val decoded = WinkTransfer.restore(raw, File(root, "decoded-$codec"))
        check(decoded is Media.Raw && decoded.main.readBytes().contentEquals(audio))
    }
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
            WinkTransfer.compress(media, rejected, codec = Codec.Brotli9, receiver = setOf(ReceiverCodec.Uncompressed))
        }
        check(!rejected.exists())
        for ((n, codec) in listOf(Codec.Default, Codec.Uncompressed, Codec.Brotli9).withIndex()) {
            val output = File(root, "$index-$n.wnkt")
            val packet = if (codec == Codec.Default) WinkTransfer.compress(media, output)
                else WinkTransfer.compress(media, output, codec = codec)
            val restored = WinkTransfer.restore(packet, File(root, "$index-$n-restored"))
            check(restored.javaClass == media.javaClass)
            check(restored.audio == null && restored.main.readBytes().contentEquals(source.readBytes()))
            if (codec == Codec.Brotli9) check(output.length() < source.length())
        }
    }
    println("Typed exact-file round trips passed")
}

private fun pcmCheck(root: File) {
    // Mono PCM16 at 16 kHz, with 8192 little-endian samples.
    val header = java.util.Base64.getDecoder().decode("UklGRiRAAABXQVZFZm10IBAAAAABAAEAgD4AAAB9AAACABAAZGF0YQBAAAA=")
    val wav = java.nio.ByteBuffer.allocate(header.size + 16384).order(java.nio.ByteOrder.LITTLE_ENDIAN)
    wav.put(header)
    repeat(8192) { wav.putShort((it * 3).toShort()) }
    val media = Media.Wav(File(root, "ramp.wav").apply { writeBytes(wav.array()) })
    val out = File(root, "ramp.wnkt")
    expectFailure<WinkTransfer.CodecUnavailable> {
        WinkTransfer.compress(media, out, Codec.DeltaPcm, setOf(ReceiverCodec.Brotli9))
    }
    expectFailure<WinkTransfer.CodecUnavailable> { WinkTransfer.compress(media, out, Codec.PngExact) }
    val packet = WinkTransfer.compress(media, out, Codec.DeltaPcm, setOf(ReceiverCodec.DeltaPcm))
    check(packet.file.readBytes()[5].toInt() == 5)
    val restored = WinkTransfer.restore(packet, File(root, "ramp-restored"))
    check(restored is Media.Wav && restored.main.readBytes().contentEquals(wav.array()))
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
    val output = File(root, "large.wnkt")
    expectFailure<WinkTransfer.CodecUnavailable> { WinkTransfer.compress(Media.Wav(source), output, Codec.DeltaPcm) }
    expectFailure<WinkTransfer.CodecUnavailable> {
        WinkTransfer.compress(Media.Wav(source), output, receiver = setOf(ReceiverCodec.DeltaPcm))
    }
    val packet = WinkTransfer.compress(Media.Wav(source), output)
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

private fun outputLimitCheck(root: File) {
    // 1,036 bytes that restore 80 MiB of zeros: header, 20 times the same block, trailer.
    fun decode(text: String): ByteArray = java.util.Base64.getDecoder().decode(text)
    val block = decode("V05LVAEDAAAAAAAADgAAAAAAAAAAAEAAAAAAAAAAAADFXIcfm///PwAkAOKxQHLvfwA=")
    val packet = WinkTransfer.TransferPacket(File(root, "small.wnkt"))
    packet.file.outputStream().use { out ->
        out.write(decode("V05LVAIAAAAAAAAAAAAABQAAAAAAAAAAAAAAAGUcFpE="))
        repeat(20) { out.write(block) }
        out.write(decode("2eiUVQ=="))
    }
    check(packet.file.length() == 1036L)
    val total = 80L * 1024 * 1024
    val directory = File(root, "small-restored")
    val before = root.list()!!.toSet()
    for (limit in listOf(0L, 64L * 1024 * 1024, total - 1)) {
        val error = runCatching { WinkTransfer.restore(packet, directory, limit) }.exceptionOrNull()
        check(error is WinkTransfer.TransferFailed && error.reason == WinkTransfer.Failure.LimitExceeded) {
            "Expected LimitExceeded at $limit, got $error"
        }
    }
    expectFailure<IllegalArgumentException> { WinkTransfer.restore(packet, directory, -1) }
    check(root.list()!!.toSet() == before)
    val restored = WinkTransfer.restore(packet, directory, total)
    check(restored is Media.Raw && restored.main.length() == total)
    println("Output limit checks passed")
}

fun main() {
    val root = Files.createTempDirectory("wink-kotlin-").toFile()
    try {
        codecChecks(root)
        exactFileChecks(root)
        pcmCheck(root)
        largeFileCheck(root)
        outputLimitCheck(root)
        val input = File(root, "ñ 😀 source\n.bin").apply { writeBytes(ByteArray(10000) { 42 }) }
        val audio = File(root, "音声.bin").apply { writeBytes(byteArrayOf(1, 2, 3)) }
        val formats = listOf(Media.Raw(input), Media.Png(input), Media.Audio(input), Media.Video(input, audio))
        for ((index, media) in formats.withIndex()) {
            val packet = WinkTransfer.compress(media, File(root, "packet-$index"))
            val output = File(root, "result-$index")
            val restored = WinkTransfer.restore(packet, output)
            check(restored.javaClass == media.javaClass)
            check(restored.main.readBytes().contentEquals(input.readBytes()))
            if (media is Media.Video) check(restored.audio!!.readBytes().contentEquals(audio.readBytes()))
            else check(restored.audio == null)
            expectFailure<IllegalArgumentException> { WinkTransfer.compress(media, packet.file) }
            expectFailure<WinkTransfer.TransferFailed> { WinkTransfer.restore(packet, output) }
        }
        for (bad in listOf(File("relative"), File(root, "bad\u0000"), File(root, "bad\uD800"), File(root, "bad\uDC00"))) {
            check(runCatching { WinkTransfer.compress(Media.Raw(bad), output = File(root, "unused")) }.isFailure)
        }
        val corrupt = File(root, "corrupt").apply { writeBytes(byteArrayOf(0)) }
        check(runCatching { WinkTransfer.restore(WinkTransfer.TransferPacket(corrupt), File(root, "bad-output")) }.isFailure)
        println("Kotlin JNI path smoke passed")
    } finally { root.deleteRecursively() }
}
