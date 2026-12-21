package dev.trywink.transfer

/** Each profile produces a new file. Restoration returns this derivative. */
enum class LossyProfile { Jpeg, AacM4a, H264Mp4, HevcMp4 }

/** Encoder availability. Input support still depends on the source format. */
class ConversionCapabilities internal constructor(
    val jpeg: Boolean,
    val aac: Boolean,
    val h264: Boolean,
    val hevc: Boolean
)
