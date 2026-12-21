package dev.trywink.transfer

import dev.trywink.transfer.WinkTransfer.Media
import dev.trywink.transfer.WinkTransfer.TransferPacket
import dev.trywink.transfer.DesktopTransfer.TranscodeFailed
import java.io.File
import java.io.IOException
import java.nio.file.Files
import java.util.concurrent.TimeUnit

@JvmSynthetic
internal fun transcode(ffmpeg: File, media: Media, output: File, profile: LossyProfile): TransferPacket =
    FFmpeg(ffmpeg).compress(media, output, profile)

@JvmSynthetic
internal fun ffmpegCapabilities(ffmpeg: File): ConversionCapabilities =
    FFmpeg(ffmpeg).capabilities()

private class FFmpeg(private val ffmpeg: File) {
    private fun runTool(args: List<String>, directory: File, operation: String, report: File? = null) {
        val process = try {
            ProcessBuilder(args).directory(directory)
                .redirectOutput(report?.let { ProcessBuilder.Redirect.to(it) } ?: ProcessBuilder.Redirect.DISCARD)
                .redirectError(ProcessBuilder.Redirect.DISCARD).start()
        } catch (e: IOException) {
            throw TranscodeFailed("Could not start ${args.first()} for $operation", e)
        }
        try {
            if (!process.waitFor(120, TimeUnit.SECONDS))
                throw TranscodeFailed("$operation timed out after 120 seconds")
            if (process.exitValue() != 0)
                throw TranscodeFailed("$operation failed (exit ${process.exitValue()}). Check the source and installed codecs.")
        } finally {
            if (process.isAlive) process.destroyForcibly().waitFor()
        }
    }

    fun capabilities(): ConversionCapabilities {
        val none = ConversionCapabilities(false, false, false, false)
        if (!ffmpeg.isAbsolute || !ffmpeg.isFile || !ffmpeg.canExecute()) return none
        val directory = Files.createTempDirectory("wink-encoders-").toFile()
        return try {
            val report = File(directory, "encoders")
            runTool(listOf(ffmpeg.path, "-nostdin", "-hide_banner", "-encoders"),
                directory, "FFmpeg encoder detection", report)
            val encoders = report.useLines { lines ->
                lines.mapNotNull { it.trim().split(Regex("\\s+"), limit = 3).getOrNull(1) }.toSet()
            }
            ConversionCapabilities("mjpeg" in encoders, "aac" in encoders,
                "libx264" in encoders, "libx265" in encoders)
        } catch (_: IOException) {
            none
        } finally { directory.deleteRecursively() }
    }

    private fun dimensions(input: File, directory: File, format: String): Pair<Int, Int> {
        val probe = File(ffmpeg.parentFile, "ffprobe")
        val report = File(directory, "dimensions")
        runTool(listOf(probe.path, "-v", "error", "-protocol_whitelist", "file",
            "-f", format,
            "-select_streams", "v", "-show_entries",
            "stream_group=type:stream_group_component=width,height:stream=width,height",
            "-of", "flat", "-i", input.path), directory, "HEIC dimension check", report)
        if (report.length() > 1024 * 1024) throw TranscodeFailed("Too many HEIC streams")
        val fields = report.readLines().associate { it.substringBefore('=') to it.substringAfter('=') }
        val prefix = when {
            fields["stream_groups.stream_group.1.type"] != null ->
                throw TranscodeFailed("Ambiguous HEIC stream groups")
            fields["stream_groups.stream_group.0.type"] == "\"Tile Grid\"" ->
                "stream_groups.stream_group.0.components.component.0"
            fields["stream_groups.stream_group.0.type"] == null && fields["streams.stream.1.width"] == null ->
                "streams.stream.0"
            else -> throw TranscodeFailed("Unsupported HEIC stream layout")
        }
        fun size(key: String) = fields["$prefix.$key"]?.toIntOrNull()?.takeIf { it > 0 }
            ?: throw TranscodeFailed("Cannot verify HEIC $key")
        return size("width") to size("height")
    }

    fun compress(media: Media, output: File, profile: LossyProfile): TransferPacket {
        val demuxer = when {
            profile == LossyProfile.Jpeg && media is Media.Jpeg -> "jpeg_pipe"
            profile == LossyProfile.Jpeg && media is Media.Webp -> "webp_pipe"
            profile == LossyProfile.Jpeg && media is Media.Heic -> "mov"
            profile == LossyProfile.AacM4a && media is Media.Wav -> "wav"
            (profile == LossyProfile.H264Mp4 || profile == LossyProfile.HevcMp4) && media is Media.Mov -> "mov"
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
                LossyProfile.H264Mp4, LossyProfile.HevcMp4 -> Media.Video(File(directory, "video.mp4"))
            }
            val options = when (profile) {
                // Mapping stream zero explicitly can select one tile of a HEIC grid.
                LossyProfile.Jpeg -> listOf("-frames:v", "1", "-c:v", "mjpeg", "-q:v", "4", "-update", "1")
                LossyProfile.AacM4a -> listOf("-map", "0:a:0", "-c:a", "aac", "-b:a", "128k")
                LossyProfile.H264Mp4, LossyProfile.HevcMp4 -> {
                    val video = if (profile == LossyProfile.HevcMp4)
                        listOf("-c:v", "libx265", "-crf", "28", "-tag:v", "hvc1", "-x265-params", "pools=2")
                    else listOf("-c:v", "libx264", "-crf", "23")
                    listOf("-map", "0:v:0", "-map", "0:a:0?") + video +
                        listOf("-vf", "pad=ceil(iw/2)*2:ceil(ih/2)*2", "-pix_fmt", "yuv420p",
                            "-c:a", "aac", "-b:a", "128k")
                }
            }
            val args = listOf(ffmpeg.path, "-nostdin", "-n", "-loglevel", "error", "-xerror",
                "-protocol_whitelist", "file", "-f", demuxer, "-i", media.main.path,
                "-map_metadata", "-1", "-map_chapters", "-1") + options + encoded.main.path
            val expected = if (media is Media.Heic) dimensions(media.main, directory, "mov") else null
            runTool(args, directory, "FFmpeg encoding of $profile")
            if (encoded.main.length() == 0L) throw TranscodeFailed("FFmpeg produced an empty file")
            if (expected != null && dimensions(encoded.main, directory, "jpeg_pipe") != expected)
                throw TranscodeFailed("FFmpeg did not restore the full HEIC dimensions")
            return WinkTransfer.compress(encoded, output, codec = WinkTransfer.Codec.Uncompressed)
        } finally {
            directory.deleteRecursively()
        }
    }
}
