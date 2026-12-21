package dev.trywink.transfer

import dev.trywink.transfer.WinkTransfer.Media
import dev.trywink.transfer.WinkTransfer.TransferPacket
import java.io.File
import java.io.IOException

/** Desktop JVM only. Supply a trusted, locally installed FFmpeg executable. */
class DesktopTransfer(private val ffmpeg: File) {
    class TranscodeFailed(message: String, cause: Throwable? = null) : IOException(message, cause)

    fun capabilities(): ConversionCapabilities = ffmpegCapabilities(ffmpeg)

    fun compress(media: Media, output: File, profile: LossyProfile): TransferPacket =
        transcode(ffmpeg, media, output, profile)
}
