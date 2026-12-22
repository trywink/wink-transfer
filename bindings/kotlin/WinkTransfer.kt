package dev.trywink.transfer

import java.io.File

/** Reversible transfer of pre-encoded files. Run off the UI thread. */
object WinkTransfer {
    enum class Codec { Default, Uncompressed, WebPLossless, DeltaBrotli6, Brotli9, PngExact, DeltaPcm }

    /** A receiver advertises concrete formats, never an automatic selection. */
    enum class ReceiverCodec { Uncompressed, WebPLossless, DeltaBrotli6, Brotli9, PngExact, DeltaPcm }

    enum class Failure { InvalidInput, LimitExceeded, Unsupported, InvalidBuffer, Internal, IO, OutputExists }
    class TransferFailed(val reason: Failure) : IllegalArgumentException("Wink Transfer failed ($reason)")

    class CodecUnavailable(message: String) : IllegalArgumentException(message)
    class NoGain(message: String) : IllegalArgumentException(message)

    /** Only video can have a separate M4A audio track. */
    sealed class Media private constructor(val main: File, val audio: File?) {
        class Raw(source: File) : Media(source, null)
        class Png(source: File) : Media(source, null)
        class Audio(source: File) : Media(source, null)
        class Video(source: File, audio: File?) : Media(source, audio) {
            constructor(source: File) : this(source, null)
        }
        class Jpeg(source: File) : Media(source, null)
        class Heic(source: File) : Media(source, null)
        class Webp(source: File) : Media(source, null)
        class Wav(source: File) : Media(source, null)
        class Mov(source: File) : Media(source, null)
    }

    /** A local packet. Its contents are checked when restored. */
    class TransferPacket(val file: File)

    @JvmStatic fun compress(media: Media, output: File): TransferPacket =
        compress(media, output, Codec.Default)

    @JvmStatic fun compress(media: Media, output: File, codec: Codec): TransferPacket =
        compress(media, output, codec, null)

    @JvmStatic fun compress(media: Media, output: File, receiver: Set<ReceiverCodec>): TransferPacket =
        compress(media, output, Codec.Default, receiver)

    /** The receiver set lists actual formats. Omit it to allow all supported formats. */
    @JvmStatic fun compress(media: Media, output: File, codec: Codec, receiver: Set<ReceiverCodec>?): TransferPacket {
        writePacket(media, output, codec, receiver)
        return TransferPacket(output)
    }

    @JvmStatic fun restore(packet: TransferPacket, outputDirectory: File): Media =
        readPacket(packet.file, outputDirectory, Long.MAX_VALUE)

    /**
     * Restore an untrusted packet. Fails with [Failure.LimitExceeded] if its files would take more
     * than [maxOutputBytes] together. A larger declared size fails before any file is created.
     */
    @JvmStatic fun restore(packet: TransferPacket, outputDirectory: File, maxOutputBytes: Long): Media {
        require(maxOutputBytes >= 0) { "Expected a nonnegative output limit" }
        return readPacket(packet.file, outputDirectory, maxOutputBytes)
    }
}
