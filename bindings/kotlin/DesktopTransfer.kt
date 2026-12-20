package dev.trywink.transfer

import dev.trywink.transfer.WinkTransfer.Media
import dev.trywink.transfer.WinkTransfer.TransferPacket
import java.io.File
import java.io.IOException
import java.nio.file.Files
import java.util.concurrent.TimeUnit

/** Each profile produces a new file. Restoration returns this derivative. */
enum class LossyProfile { Jpeg, AacM4a, H264Mp4 }

/** Desktop JVM only. Supply a trusted, locally installed FFmpeg executable. */
class DesktopTransfer(private val ffmpeg: File) {
    class TranscodeFailed(message: String, cause: Throwable? = null) : IOException(message, cause)

    fun compress(media: Media<File>, output: File, profile: LossyProfile): TransferPacket {
        val demuxer = when {
            profile == LossyProfile.Jpeg && media is Media.Jpeg -> "jpeg_pipe"
            profile == LossyProfile.Jpeg && media is Media.Webp -> "webp_pipe"
            profile == LossyProfile.Jpeg && media is Media.Heic -> "mov"
            profile == LossyProfile.AacM4a && media is Media.Wav -> "wav"
            profile == LossyProfile.H264Mp4 && media is Media.Mov -> "mov"
            else -> throw WinkTransfer.CodecUnavailable("$profile cannot encode this media type")
        }
        if (!ffmpeg.isAbsolute || !ffmpeg.isFile || !ffmpeg.canExecute())
            throw TranscodeFailed("Expected an absolute path to an executable FFmpeg binary")
        require(media.main.isAbsolute && media.main.isFile) { "Expected an absolute source file" }
        require(output.isAbsolute && !output.exists()) { "Expected a new absolute packet path" }
        val directory = Files.createTempDirectory("wink-transcode-").toFile()
        try {
            val encoded = when (profile) {
                LossyProfile.Jpeg -> Media.Jpeg(File(directory, "image.jpg"))
                LossyProfile.AacM4a -> Media.Audio(File(directory, "audio.m4a"))
                LossyProfile.H264Mp4 -> Media.Video(File(directory, "video.mp4"))
            }
            val options = when (profile) {
                LossyProfile.Jpeg -> listOf("-map", "0:v:0", "-frames:v", "1", "-c:v", "mjpeg", "-q:v", "4", "-update", "1")
                LossyProfile.AacM4a -> listOf("-map", "0:a:0", "-c:a", "aac", "-b:a", "128k")
                LossyProfile.H264Mp4 -> listOf("-map", "0:v:0", "-map", "0:a:0?", "-c:v", "libx264",
                    "-crf", "23", "-vf", "pad=ceil(iw/2)*2:ceil(ih/2)*2", "-pix_fmt", "yuv420p",
                    "-c:a", "aac", "-b:a", "128k")
            }
            val args = listOf(ffmpeg.path, "-nostdin", "-n", "-loglevel", "error", "-xerror",
                "-protocol_whitelist", "file", "-f", demuxer, "-i", media.main.path,
                "-map_metadata", "-1", "-map_chapters", "-1") + options + encoded.main.path
            val process = try {
                ProcessBuilder(args).directory(directory).redirectOutput(ProcessBuilder.Redirect.DISCARD)
                    .redirectError(ProcessBuilder.Redirect.DISCARD).start()
            } catch (e: IOException) {
                throw TranscodeFailed("Could not start FFmpeg", e)
            }
            try {
                if (!process.waitFor(120, TimeUnit.SECONDS))
                    throw TranscodeFailed("FFmpeg timed out after 120 seconds")
                if (process.exitValue() != 0 || encoded.main.length() == 0L)
                    throw TranscodeFailed("FFmpeg failed to encode $profile (exit ${process.exitValue()}). Check the source and installed codecs.")
            } finally {
                if (process.isAlive) process.destroyForcibly().waitFor()
            }
            return WinkTransfer.compress(encoded, output, codec = WinkTransfer.Codec.Original)
        } finally {
            directory.deleteRecursively()
        }
    }
}
