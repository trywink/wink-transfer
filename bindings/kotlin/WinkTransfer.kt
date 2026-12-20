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
        class Jpeg<T>(source: T) : Media<T>(JPEG, source, null, Codec.Auto)
        class Heic<T>(source: T) : Media<T>(HEIC, source, null, Codec.Auto)
        class Webp<T>(source: T) : Media<T>(WEBP, source, null, Codec.Auto)
        class Wav<T>(source: T) : Media<T>(WAV, source, null, Codec.Auto)
        class Mov<T>(source: T) : Media<T>(MOV, source, null, Codec.Auto)
        /** Brotli applies exclusively to a separate audio track. */
        class Video<T>(source: T, audio: T?, codec: Codec.Audio) : Media<T>(VIDEO, source, audio, codec) {
            constructor(source: T, audio: T? = null) : this(source, audio, Codec.Auto)
        }
    }

    /** A local transfer packet. Its contents are checked when restored. */
    data class TransferPacket(val file: java.io.File)

    @JvmStatic @JvmName("compressToPacket")
    fun compress(media: Media<java.io.File>, output: java.io.File): TransferPacket {
        encode(media, output, ALL)
        return TransferPacket(output)
    }

    @JvmStatic @JvmName("compressToPacket")
    fun compress(media: Media<java.io.File>, output: java.io.File, receiver: Set<Codec.Format>): TransferPacket {
        encode(media, output, mask(receiver))
        return TransferPacket(output)
    }

    /** A call-site selection overrides the legacy codec stored on the media. */
    @JvmStatic @JvmName("compressToPacket")
    fun compress(
        media: Media<java.io.File>,
        output: java.io.File,
        codec: Codec,
        receiver: Set<Codec.Format>? = null
    ): TransferPacket {
        encode(media, output, receiver?.let(::mask) ?: ALL, codec)
        return TransferPacket(output)
    }

    @JvmStatic fun restore(packet: TransferPacket, outputDirectory: java.io.File): Media<java.io.File> {
        val main = java.io.File(outputDirectory, "main")
        return when (decompress(packet.file, outputDirectory)) {
            RAW -> Media.Raw(main)
            PNG -> Media.Png(main)
            AUDIO -> Media.Audio(main)
            JPEG -> Media.Jpeg(main)
            HEIC -> Media.Heic(main)
            WEBP -> Media.Webp(main)
            WAV -> Media.Wav(main)
            MOV -> Media.Mov(main)
            VIDEO -> Media.Video(main, java.io.File(outputDirectory, "audio").takeIf { it.isFile })
            else -> throw IllegalArgumentException("Invalid media kind")
        }
    }

    // Retain descriptors for already compiled clients.
    @JvmStatic @JvmSynthetic @JvmName("compress")
    internal fun writeLegacy(media: Media<java.io.File>, output: java.io.File) =
        encode(media, output, ALL)
    @JvmStatic @JvmSynthetic @JvmName("compress")
    internal fun writeLegacy(media: Media<java.io.File>, output: java.io.File, receiver: Set<Codec.Format>) =
        encode(media, output, mask(receiver))
    private fun encode(media: Media<java.io.File>, output: java.io.File, supported: Int, codec: Codec = media.codec) =
        encodePaths(media.kind, codec.request, supported, path(media.main), media.audio?.let(::path), path(output))

    @JvmStatic @JvmSynthetic @JvmName("compress") internal fun compress(media: Media<java.nio.ByteBuffer>): ByteArray =
        encode(media, ALL)
    @JvmStatic @JvmSynthetic @JvmName("compress") internal fun compress(media: Media<java.nio.ByteBuffer>, receiver: Set<Codec.Format>): ByteArray =
        encode(media, mask(receiver))
    private fun encode(media: Media<java.nio.ByteBuffer>, supported: Int): ByteArray {
        val audio = media.audio
        require(media.main.isDirect && (audio == null || audio.isDirect)) { "Direct buffers required" }
        return encodeDirect(media.kind, media.codec.request, supported, media.main.slice(), audio?.slice())
    }
    @JvmStatic @JvmName("compressArray") @JvmSynthetic internal fun compress(media: Media<ByteArray>): ByteArray =
        encodeArray(media.kind, media.codec.request, ALL, media.main, media.audio ?: byteArrayOf())
    @JvmStatic @JvmName("compressArray") @JvmSynthetic internal fun compress(media: Media<ByteArray>, receiver: Set<Codec.Format>): ByteArray =
        encodeArray(media.kind, media.codec.request, mask(receiver), media.main, media.audio ?: byteArrayOf())
    @JvmStatic private external fun encodeArray(kind: Int, codec: Int, supported: Int, input: ByteArray, audio: ByteArray): ByteArray
    @JvmStatic private external fun encodeDirect(kind: Int, codec: Int, supported: Int, input: java.nio.ByteBuffer, audio: java.nio.ByteBuffer?): ByteArray
    @JvmStatic private external fun encodePaths(kind: Int, codec: Int, supported: Int, input: ByteArray, audio: ByteArray?, output: ByteArray)
    const val RAW = 0
    const val PNG = 1
    const val AUDIO = 2
    const val VIDEO = 3
    private const val JPEG = 4
    private const val HEIC = 5
    private const val WEBP = 6
    private const val WAV = 7
    private const val MOV = 8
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
    private class Packet(val kind: Int, val main: ByteArray, val audio: ByteArray) {
        fun asMedia(): Media<ByteArray> = when (kind) {
            RAW -> Media.Raw(main)
            PNG -> Media.Png(main)
            AUDIO -> Media.Audio(main)
            JPEG -> Media.Jpeg(main)
            HEIC -> Media.Heic(main)
            WEBP -> Media.Webp(main)
            WAV -> Media.Wav(main)
            MOV -> Media.Mov(main)
            VIDEO -> Media.Video(main, audio.takeIf { it.isNotEmpty() })
            else -> throw IllegalArgumentException("Invalid media kind")
        }
    }
    external fun version(): Int
    // Compatibility ABI for existing JVM callers.
    @JvmStatic @JvmSynthetic @JvmName("pack") internal external fun pack(kind: Int, input: ByteArray, audio: ByteArray = byteArrayOf()): ByteArray
    // The JNI decoder constructs Packet internally.
    @JvmStatic private external fun unpack(packet: ByteArray): Packet
    @JvmStatic @JvmSynthetic @JvmName("compress") internal fun compress(kind: Int, input: ByteArray, audio: ByteArray = byteArrayOf()): ByteArray = pack(kind, input, audio)
    @JvmSynthetic internal fun decompress(packet: ByteArray): Media<ByteArray> = unpack(packet).asMedia()
    @JvmStatic @JvmSynthetic @JvmName("compress") internal fun compress(kind: Int, input: java.nio.ByteBuffer, audio: java.nio.ByteBuffer? = null): ByteArray {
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
    @JvmStatic @JvmSynthetic @JvmName("compress") internal fun compress(kind: Int, input: java.io.File, audio: java.io.File? = null, output: java.io.File) {
        compressPaths(kind, path(input), audio?.let { path(it) }, path(output))
    }
    @JvmStatic @JvmSynthetic @JvmName("decompress") internal fun decompress(input: java.io.File, outputDirectory: java.io.File): Int =
        decompressPaths(path(input), path(outputDirectory))
    @JvmStatic private external fun compressPaths(kind: Int, input: ByteArray, audio: ByteArray?, output: ByteArray)
    @JvmStatic private external fun decompressPaths(input: ByteArray, output: ByteArray): Int
}
