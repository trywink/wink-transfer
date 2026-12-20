package dev.trywink.transfer

import dev.trywink.transfer.WinkTransfer.Media
import dev.trywink.transfer.WinkTransfer.TransferPacket
import java.io.File
import java.io.IOException

/** Each profile produces a new file. Restoration returns this derivative. */
enum class LossyProfile { Jpeg, AacM4a, H264Mp4 }

/** Desktop JVM only. Supply a trusted, locally installed FFmpeg executable. */
class DesktopTransfer(private val ffmpeg: File) {
    class TranscodeFailed(message: String, cause: Throwable? = null) : IOException(message, cause)

    fun compress(media: Media, output: File, profile: LossyProfile): TransferPacket =
        transcode(ffmpeg, media, output, profile)
}
