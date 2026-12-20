package dev.trywink.transfer

/** Reversible transfer of pre-encoded media. Run off the UI thread. */
object WinkTransfer {
    /** A request is separate from the set of formats the recipient can read. */
    sealed interface Codec {
        sealed interface Png : Codec
        sealed interface Audio : Codec
        sealed interface Common : Png, Audio
        sealed interface Format : Codec
        object Auto : Common
        object Original : Common, Format
        object WebPLossless : Png, Format
        object DeltaBrotli6 : Png, Format
        object Brotli9 : Audio, Format
    }

    class CodecUnavailable(message: String) : IllegalArgumentException(message)
    class NoGain(message: String) : IllegalArgumentException(message)

    private val Codec.request: Int get() = when (this) {
        Codec.Auto -> 0
        Codec.Original -> 1
        Codec.WebPLossless -> 2
        Codec.DeltaBrotli6 -> 3
        Codec.Brotli9 -> 4
    }
    private fun mask(receiver: Set<Codec.Format>) =
        receiver.fold(0) { bits, codec -> bits or (1 shl (codec.request - 1)) }
    private const val ALL = 15

    /** Input storage stays with the caller. Only a video can have a second track. */
    sealed class Media<T>(internal val kind: Int, val main: T, val audio: T?, val codec: Codec) {
        class Raw<T>(source: T, codec: Codec.Common) : Media<T>(RAW, source, null, codec) {
            constructor(source: T) : this(source, Codec.Auto)
        }
        class Png<T>(source: T, codec: Codec.Png) : Media<T>(PNG, source, null, codec) {
            constructor(source: T) : this(source, Codec.Auto)
        }
        class Audio<T>(source: T, codec: Codec.Audio) : Media<T>(AUDIO, source, null, codec) {
            constructor(source: T) : this(source, Codec.Auto)
        }
        /** Brotli applies exclusively to a separate audio track. */
        class Video<T>(source: T, audio: T?, codec: Codec.Audio) : Media<T>(VIDEO, source, audio, codec) {
            constructor(source: T, audio: T? = null) : this(source, audio, Codec.Auto)
        }
    }

    @JvmStatic fun compress(media: Media<java.io.File>, output: java.io.File) =
        encode(media, output, ALL)
    @JvmStatic fun compress(media: Media<java.io.File>, output: java.io.File, receiver: Set<Codec.Format>) =
        encode(media, output, mask(receiver))
    private fun encode(media: Media<java.io.File>, output: java.io.File, supported: Int) =
        encodePaths(media.kind, media.codec.request, supported, path(media.main), media.audio?.let(::path), path(output))

    @JvmStatic fun compress(media: Media<java.nio.ByteBuffer>): ByteArray =
        encode(media, ALL)
    @JvmStatic fun compress(media: Media<java.nio.ByteBuffer>, receiver: Set<Codec.Format>): ByteArray =
        encode(media, mask(receiver))
    private fun encode(media: Media<java.nio.ByteBuffer>, supported: Int): ByteArray {
        val audio = media.audio
        require(media.main.isDirect && (audio == null || audio.isDirect)) { "Direct buffers required" }
        return encodeDirect(media.kind, media.codec.request, supported, media.main.slice(), audio?.slice())
    }
    @JvmStatic @JvmName("compressArray") fun compress(media: Media<ByteArray>): ByteArray =
        encodeArray(media.kind, media.codec.request, ALL, media.main, media.audio ?: byteArrayOf())
    @JvmStatic @JvmName("compressArray") fun compress(media: Media<ByteArray>, receiver: Set<Codec.Format>): ByteArray =
        encodeArray(media.kind, media.codec.request, mask(receiver), media.main, media.audio ?: byteArrayOf())
    @JvmStatic private external fun encodeArray(kind: Int, codec: Int, supported: Int, input: ByteArray, audio: ByteArray): ByteArray
    @JvmStatic private external fun encodeDirect(kind: Int, codec: Int, supported: Int, input: java.nio.ByteBuffer, audio: java.nio.ByteBuffer?): ByteArray
    @JvmStatic private external fun encodePaths(kind: Int, codec: Int, supported: Int, input: ByteArray, audio: ByteArray?, output: ByteArray)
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
