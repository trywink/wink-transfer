package dev.trywink.transfer

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaCodecList
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import dev.trywink.transfer.WinkTransfer.Media
import java.io.File
import java.nio.ByteBuffer

@JvmSynthetic
internal fun androidCapabilities(): ConversionCapabilities {
    val codecs = MediaCodecList(MediaCodecList.REGULAR_CODECS)
    fun available(format: MediaFormat) = codecs.findEncoderForFormat(format) != null
    fun video(mime: String) = available(MediaFormat.createVideoFormat(mime, 640, 360).apply {
        setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface)
        setInteger(MediaFormat.KEY_FRAME_RATE, 30)
        setInteger(MediaFormat.KEY_BIT_RATE, 900_000)
    })
    return ConversionCapabilities(true,
        available(MediaFormat.createAudioFormat(MediaFormat.MIMETYPE_AUDIO_AAC, 48000, 1)),
        video(MediaFormat.MIMETYPE_VIDEO_AVC), video(MediaFormat.MIMETYPE_VIDEO_HEVC))
}

private fun unavailable(reason: String): Nothing = throw WinkTransfer.CodecUnavailable(reason)

@JvmSynthetic
internal fun convertAndroid(media: Media, profile: LossyProfile, file: File): Media {
    when (profile) {
        LossyProfile.Jpeg -> {
            if (media !is Media.Jpeg && media !is Media.Webp && media !is Media.Heic)
                unavailable("JPEG requires a JPEG, HEIC or WebP source")
            val bitmap = BitmapFactory.decodeFile(media.main.path) ?: unavailable("Cannot decode image")
            try {
                file.outputStream().use { check(bitmap.compress(Bitmap.CompressFormat.JPEG, 85, it)) }
            } finally { bitmap.recycle() }
            return Media.Jpeg(file)
        }
        LossyProfile.AacM4a -> {
            if (media !is Media.Wav) unavailable("AAC requires a PCM WAV source")
            mux(media.main, file) { source, muxer -> encodeAudio(source, muxer) }
            return Media.Audio(file)
        }
        LossyProfile.H264Mp4, LossyProfile.HevcMp4 -> {
            if (media !is Media.Mov) unavailable("MP4 requires a MOV source")
            val mime = if (profile == LossyProfile.HevcMp4) MediaFormat.MIMETYPE_VIDEO_HEVC
                else MediaFormat.MIMETYPE_VIDEO_AVC
            mux(media.main, file) { source, muxer -> encodeVideo(source, muxer, mime) }
            return Media.Video(file)
        }
    }
}

private fun mux(input: File, output: File, convert: (MediaExtractor, MediaMuxer) -> Unit) {
    val source = MediaExtractor()
    try {
        input.inputStream().use { source.setDataSource(it.fd) }
        val muxer = MediaMuxer(output.path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        try {
            convert(source, muxer)
            muxer.stop()
        } finally { muxer.release() }
    } finally { source.release() }
}

private fun MediaExtractor.track(prefix: String) = (0 until trackCount).firstOrNull {
    getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith(prefix) == true
}

private fun encoder(format: MediaFormat): MediaCodec {
    val name = MediaCodecList(MediaCodecList.REGULAR_CODECS).findEncoderForFormat(format)
        ?: unavailable("No device encoder for ${format.getString(MediaFormat.KEY_MIME)}")
    val codec = MediaCodec.createByCodecName(name)
    try {
        codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
        return codec
    } catch (e: Exception) {
        codec.release()
        unavailable("Encoder $name rejected the requested format")
    }
}

private const val EOS = MediaCodec.BUFFER_FLAG_END_OF_STREAM

/** Feed at most one sample at a time and drain encoded data before feeding again. */
private fun drain(encoder: MediaCodec, muxer: MediaMuxer, feed: () -> Boolean) {
    val info = MediaCodec.BufferInfo()
    var track = -1
    var wroteSample = false
    var lastProgress = System.nanoTime()
    while (true) {
        check(System.nanoTime() - lastProgress < 30_000_000_000L) { "Codec stalled" }
        if (feed()) lastProgress = System.nanoTime()
        val index = encoder.dequeueOutputBuffer(info, 1_000)
        if (index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
            track = muxer.addTrack(encoder.outputFormat)
            muxer.start()
        } else if (index >= 0) {
            try {
                if (info.size > 0 && info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG == 0) {
                    muxer.writeSampleData(track, checkNotNull(encoder.getOutputBuffer(index)), info)
                    wroteSample = true
                }
            } finally { encoder.releaseOutputBuffer(index, false) }
            lastProgress = System.nanoTime()
            if (info.flags and EOS != 0) break
        }
    }
    check(wroteSample) { "Empty encoded track" }
}

private fun encodeAudio(source: MediaExtractor, muxer: MediaMuxer) {
    val track = source.track("audio/") ?: unavailable("No PCM audio track")
    val input = source.getTrackFormat(track)
    if (input.getString(MediaFormat.KEY_MIME) != MediaFormat.MIMETYPE_AUDIO_RAW ||
        (input.containsKey(MediaFormat.KEY_PCM_ENCODING) &&
            input.getInteger(MediaFormat.KEY_PCM_ENCODING) != AudioFormat.ENCODING_PCM_16BIT))
        unavailable("Expected signed PCM16 WAV")
    val channels = input.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
    if (channels !in 1..2) unavailable("Expected mono or stereo WAV")
    val rate = input.getInteger(MediaFormat.KEY_SAMPLE_RATE)
    val format = MediaFormat.createAudioFormat(MediaFormat.MIMETYPE_AUDIO_AAC, rate, channels).apply {
        setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC)
        setInteger(MediaFormat.KEY_BIT_RATE, 128000)
    }
    source.selectTrack(track)
    val codec = encoder(format)
    try {
        codec.start()
        val pcm = ByteBuffer.allocateDirect(65536)
        pcm.limit(0)
        var frames = 0L
        var ended = false
        drain(codec, muxer) {
            val index = if (ended) -1 else codec.dequeueInputBuffer(1_000)
            if (index < 0) return@drain false
            if (!pcm.hasRemaining()) {
                pcm.clear()
                val count = source.readSampleData(pcm, 0)
                ended = count < 0
                pcm.position(0)
                pcm.limit(count.coerceAtLeast(0))
                if (!ended) source.advance()
            }
            val buffer = checkNotNull(codec.getInputBuffer(index))
            val size = minOf(pcm.remaining(), buffer.remaining())
            check(size % (channels * 2) == 0)
            val limit = pcm.limit()
            pcm.limit(pcm.position() + size)
            buffer.put(pcm)
            pcm.limit(limit)
            codec.queueInputBuffer(index, 0, size, frames * 1_000_000 / rate, if (ended) EOS else 0)
            frames += size / (channels * 2)
            true
        }
    } finally { codec.release() }
}

private fun encodeVideo(source: MediaExtractor, muxer: MediaMuxer, mime: String) {
    val track = source.track("video/") ?: unavailable("No decodable video track")
    val audio = source.track("audio/")
    val audioOutput = audio?.let {
        val format = source.getTrackFormat(it)
        if (format.getString(MediaFormat.KEY_MIME) != MediaFormat.MIMETYPE_AUDIO_AAC)
            unavailable("MOV audio must already be AAC")
        muxer.addTrack(format)
    }
    val input = source.getTrackFormat(track)
    if (input.containsKey(MediaFormat.KEY_ROTATION)) {
        muxer.setOrientationHint(input.getInteger(MediaFormat.KEY_ROTATION))
        input.setInteger(MediaFormat.KEY_ROTATION, 0)
    }
    val width = input.getInteger(MediaFormat.KEY_WIDTH)
    val height = input.getInteger(MediaFormat.KEY_HEIGHT)
    val format = MediaFormat.createVideoFormat(mime, width, height).apply {
        setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface)
        setInteger(MediaFormat.KEY_BIT_RATE, 900_000)
        setInteger(MediaFormat.KEY_FRAME_RATE, if (input.containsKey(MediaFormat.KEY_FRAME_RATE))
            input.getInteger(MediaFormat.KEY_FRAME_RATE) else 30)
        setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 2)
    }
    source.selectTrack(track)
    val encoder = encoder(format)
    try {
        val surface = encoder.createInputSurface()
        try {
            encoder.start()
            val decoder = MediaCodec.createDecoderByType(checkNotNull(input.getString(MediaFormat.KEY_MIME)))
            try {
                decoder.configure(input, surface, null, 0)
                decoder.start()
                val info = MediaCodec.BufferInfo()
                var eof = false
                var ended = false
                drain(encoder, muxer) {
                    if (ended) return@drain false
                    val index = if (eof) -1 else decoder.dequeueInputBuffer(1_000)
                    if (index >= 0) {
                        val count = source.readSampleData(checkNotNull(decoder.getInputBuffer(index)), 0)
                        eof = count < 0
                        decoder.queueInputBuffer(index, 0, count.coerceAtLeast(0),
                            if (eof) 0 else source.sampleTime, if (eof) EOS else 0)
                        if (!eof) source.advance()
                    }
                    val decoded = decoder.dequeueOutputBuffer(info, 1_000)
                    if (decoded >= 0) {
                        decoder.releaseOutputBuffer(decoded, info.size > 0)
                        ended = info.flags and EOS != 0
                        if (ended) encoder.signalEndOfInputStream()
                    }
                    index >= 0 || decoded >= 0
                }
            } finally { decoder.release() }
        } finally { surface.release() }
    } finally { encoder.release() }
    if (audio != null && audioOutput != null) {
        source.unselectTrack(track)
        source.selectTrack(audio)
        source.seekTo(0, MediaExtractor.SEEK_TO_CLOSEST_SYNC)
        val buffer = ByteBuffer.allocateDirect(65536)
        val info = MediaCodec.BufferInfo()
        while (true) {
            buffer.clear()
            val size = source.readSampleData(buffer, 0)
            if (size < 0) break
            info.set(0, size, source.sampleTime, MediaCodec.BUFFER_FLAG_KEY_FRAME)
            muxer.writeSampleData(audioOutput, buffer, info)
            source.advance()
        }
    }
}
