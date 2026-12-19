package dev.trywink.transfer

/** Reversible transfer of pre-encoded media. Run off the UI thread. */
object WinkTransfer {
    /** Input storage stays with the caller. Only a video can have a second track. */
    sealed class Media<T>(internal val kind: Int, val main: T, val audio: T? = null) {
        class Raw<T>(source: T) : Media<T>(RAW, source)
        class Png<T>(source: T) : Media<T>(PNG, source)
        class Audio<T>(source: T) : Media<T>(AUDIO, source)
        class Video<T>(source: T, audio: T? = null) : Media<T>(VIDEO, source, audio)
    }

    @JvmStatic fun compress(media: Media<java.io.File>, output: java.io.File) =
        compress(media.kind, media.main, media.audio, output)
    @JvmStatic fun compress(media: Media<java.nio.ByteBuffer>): ByteArray =
        compress(media.kind, media.main, media.audio)
    @JvmStatic @JvmName("compressArray") fun compress(media: Media<ByteArray>): ByteArray =
        compress(media.kind, media.main, media.audio ?: byteArrayOf())
    const val RAW = 0
    const val PNG = 1
    const val AUDIO = 2
    const val VIDEO = 3
    init {
        System.loadLibrary("wink_transfer_jni")
        check(version() == 1) { "Unsupported Wink Transfer ABI" }
    }
    data class Packet(val kind: Int, val main: ByteArray, val audio: ByteArray) {
        fun asMedia(): Media<ByteArray> = when (kind) {
            RAW -> Media.Raw(main)
            PNG -> Media.Png(main)
            AUDIO -> Media.Audio(main)
            VIDEO -> Media.Video(main, audio.takeIf { it.isNotEmpty() })
            else -> throw IllegalArgumentException("Invalid media kind")
        }
    }
    external fun version(): Int
    // Compatibility ABI for existing JVM callers.
    @JvmStatic external fun pack(kind: Int, input: ByteArray, audio: ByteArray = byteArrayOf()): ByteArray
    // Compatibility ABI for existing JVM callers.
    @JvmStatic external fun unpack(packet: ByteArray): Packet
    @JvmStatic fun compress(kind: Int, input: ByteArray, audio: ByteArray = byteArrayOf()): ByteArray = pack(kind, input, audio)
    @JvmStatic fun decompress(packet: ByteArray): Packet = unpack(packet)
    @JvmStatic fun compress(kind: Int, input: java.nio.ByteBuffer, audio: java.nio.ByteBuffer? = null): ByteArray {
        require(input.isDirect && (audio == null || audio.isDirect)) { "Direct buffers required" }
        return compressDirect(kind, input.slice(), audio?.slice())
    }
    @JvmStatic private external fun compressDirect(kind: Int, input: java.nio.ByteBuffer, audio: java.nio.ByteBuffer?): ByteArray
    private fun path(file: java.io.File): ByteArray {
        val value = file.path
        require(file.isAbsolute && '\u0000' !in value) { "Expected absolute local path without NUL" }
        val encoder = Charsets.UTF_8.newEncoder()
            .onMalformedInput(java.nio.charset.CodingErrorAction.REPORT)
            .onUnmappableCharacter(java.nio.charset.CodingErrorAction.REPORT)
        val encoded = encoder.encode(java.nio.CharBuffer.wrap(value))
        return ByteArray(encoded.remaining()).also { encoded.get(it) }
    }
    @JvmStatic fun compress(kind: Int, input: java.io.File, audio: java.io.File? = null, output: java.io.File) {
        compressPaths(kind, path(input), audio?.let { path(it) }, path(output))
    }
    @JvmStatic fun decompress(input: java.io.File, outputDirectory: java.io.File): Int =
        decompressPaths(path(input), path(outputDirectory))
    @JvmStatic private external fun compressPaths(kind: Int, input: ByteArray, audio: ByteArray?, output: ByteArray)
    @JvmStatic private external fun decompressPaths(input: ByteArray, output: ByteArray): Int
}
