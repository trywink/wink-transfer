package dev.trywink.transfer

import dev.trywink.transfer.WinkTransfer.Media
import dev.trywink.transfer.WinkTransfer.TransferPacket
import java.io.File
import java.io.IOException

/** Android-only conversion with platform codecs. Call off the main thread. */
object AndroidTransfer {
    class TranscodeFailed(message: String, cause: Throwable? = null) : IOException(message, cause)

    @JvmStatic fun capabilities(): ConversionCapabilities = androidCapabilities()

    @JvmStatic fun compress(media: Media, output: File, profile: LossyProfile): TransferPacket {
        require(media.main.isAbsolute && media.main.isFile) { "Expected a local source file" }
        require(output.isAbsolute && !output.exists()) { "Expected a new absolute packet path" }
        val converted = File.createTempFile("wink-", ".media", output.parentFile)
        try {
            val encoded = try {
                convertAndroid(media, profile, converted)
            } catch (e: WinkTransfer.CodecUnavailable) {
                throw e
            } catch (e: Exception) {
                throw TranscodeFailed("Android conversion failed for $profile", e)
            }
            return WinkTransfer.compress(encoded, output, WinkTransfer.Codec.Uncompressed)
        } finally {
            converted.delete()
        }
    }
}
