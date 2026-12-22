package dev.trywink.transfer

import dev.trywink.transfer.WinkTransfer.Codec
import dev.trywink.transfer.WinkTransfer.Media
import dev.trywink.transfer.WinkTransfer.Failure
import dev.trywink.transfer.WinkTransfer.ReceiverCodec
import java.io.File

// Keep numeric ABI values and UTF-8 path storage inside this file.
private object NativeFiles {
    private fun loadNativeLibrary() {
        val name = "wink_transfer_jni"
        if (System.getProperty("java.vm.name") == "Dalvik") {
            System.loadLibrary(name)
            return
        }
        val fileName = System.mapLibraryName(name)
        val native = WinkTransfer::class.java.getResourceAsStream("/dev/trywink/transfer/native/$fileName")
        if (native == null) {
            // Local builds supply JNI via the platform loader.
            System.loadLibrary(name)
            return
        }
        native.use { input ->
            val file = java.io.File.createTempFile("wink-transfer-", "-$fileName")
            try {
                file.outputStream().use { input.copyTo(it) }
                System.load(file.absolutePath)
            } finally {
                // Both supported desktop platforms allow unlinking a loaded library.
                if (!file.delete()) file.deleteOnExit()
            }
        }
    }

    init {
        loadNativeLibrary()
        check(version() == 1) { "Unsupported Wink Transfer ABI" }
    }

    private external fun version(): Int
    private external fun encodePaths(
        kind: Int, codec: Int, supported: Int, input: ByteArray, audio: ByteArray?, output: ByteArray
    ): Int
    private external fun decompressPaths(input: ByteArray, output: ByteArray, maxOutput: Long): Int

    private fun fail(status: Int): Nothing {
        val reason = when (status) {
            1 -> Failure.InvalidInput
            2 -> Failure.LimitExceeded
            3 -> Failure.Unsupported
            4 -> Failure.InvalidBuffer
            6 -> Failure.IO
            7 -> Failure.OutputExists
            8 -> throw WinkTransfer.CodecUnavailable("Codec unavailable for this input or receiver")
            9 -> throw WinkTransfer.NoGain("Selected codec did not reduce the payload")
            else -> Failure.Internal
        }
        throw WinkTransfer.TransferFailed(reason)
    }

    private fun path(file: File): ByteArray {
        val value = file.path
        require(file.isAbsolute && '\u0000' !in value) { "Expected absolute local path without NUL" }
        val encoder = Charsets.UTF_8.newEncoder()
            .onMalformedInput(java.nio.charset.CodingErrorAction.REPORT)
            .onUnmappableCharacter(java.nio.charset.CodingErrorAction.REPORT)
        val encoded = encoder.encode(java.nio.CharBuffer.wrap(value))
        return ByteArray(encoded.remaining()).also { encoded.get(it) }
    }

    private fun request(codec: Codec) = when (codec) {
        Codec.Default -> 0
        Codec.Uncompressed -> 1
        Codec.WebPLossless -> 2
        Codec.DeltaBrotli6 -> 3
        Codec.Brotli9 -> 4
        Codec.PngExact -> 5
        Codec.DeltaPcm -> 6
    }

    private fun capabilities(receiver: Set<ReceiverCodec>): Int =
        receiver.fold(0) { bits, codec ->
            bits or when (codec) {
                ReceiverCodec.Uncompressed -> 1
                ReceiverCodec.WebPLossless -> 2
                ReceiverCodec.DeltaBrotli6 -> 4
                ReceiverCodec.Brotli9 -> 8
                ReceiverCodec.PngExact -> 16
                ReceiverCodec.DeltaPcm -> 32
            }
        }

    fun write(media: Media, output: File, codec: Codec, receiver: Set<ReceiverCodec>?) {
        val kind = when (media) {
            is Media.Raw -> 0
            is Media.Png -> 1
            is Media.Audio -> 2
            is Media.Video -> 3
            is Media.Jpeg -> 4
            is Media.Heic -> 5
            is Media.Webp -> 6
            is Media.Wav -> 7
            is Media.Mov -> 8
        }
        val status = encodePaths(kind, request(codec), receiver?.let(::capabilities) ?: 63,
            path(media.main), media.audio?.let(::path), path(output))
        if (status != 0) fail(status)
    }

    fun read(input: File, directory: File, maxOutput: Long): Media {
        val main = File(directory, "main")
        val kind = decompressPaths(path(input), path(directory), maxOutput)
        if (kind < 0) fail(-kind)
        return when (kind) {
            0 -> Media.Raw(main)
            1 -> Media.Png(main)
            2 -> Media.Audio(main)
            3 -> Media.Video(main, File(directory, "audio").takeIf { it.isFile })
            4 -> Media.Jpeg(main)
            5 -> Media.Heic(main)
            6 -> Media.Webp(main)
            7 -> Media.Wav(main)
            8 -> Media.Mov(main)
            else -> throw WinkTransfer.TransferFailed(Failure.Unsupported)
        }
    }
}

@JvmSynthetic
internal fun writePacket(media: Media, output: File, codec: Codec, receiver: Set<ReceiverCodec>?) =
    NativeFiles.write(media, output, codec, receiver)

@JvmSynthetic
internal fun readPacket(input: File, directory: File, maxOutput: Long): Media =
    NativeFiles.read(input, directory, maxOutput)
