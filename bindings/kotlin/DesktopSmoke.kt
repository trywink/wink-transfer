import dev.trywink.transfer.DesktopTransfer
import dev.trywink.transfer.LossyProfile
import dev.trywink.transfer.WinkTransfer
import dev.trywink.transfer.WinkTransfer.Media
import java.io.File

fun main(args: Array<String>) {
    val desktop = DesktopTransfer(File(args[0]))
    with(desktop.capabilities()) { check(jpeg && aac && h264 && hevc) }
    val root = File(args[1])
    val inputs = listOf(
        Media.Jpeg(File(root, "image.jpg")) to LossyProfile.Jpeg,
        Media.Webp(File(root, "image.webp")) to LossyProfile.Jpeg,
        Media.Heic(File(root, "image.heic")) to LossyProfile.Jpeg,
        Media.Wav(File(root, "sound.wav")) to LossyProfile.AacM4a,
        Media.Mov(File(root, "movie.mov")) to LossyProfile.H264Mp4,
        Media.Mov(File(root, "movie.mov")) to LossyProfile.HevcMp4
    )
    for ((media, profile) in inputs) {
        val name = if (profile == LossyProfile.HevcMp4) "hevc" else media.main.extension
        val packet = desktop.compress(media, File(root, "$name.wnkt"), profile)
        val restored = WinkTransfer.restore(packet, File(root, "$name-result"))
        check(when (profile) {
            LossyProfile.Jpeg -> restored is Media.Jpeg
            LossyProfile.AacM4a -> restored is Media.Audio
            LossyProfile.H264Mp4, LossyProfile.HevcMp4 -> restored is Media.Video
        })
        check(restored.main.length() > 0 && restored.audio == null)
        println("$name -> $profile restored")
    }
    val rejected = File(root, "rejected.wnkt")
    val error = runCatching { desktop.compress(inputs.first().first, rejected, LossyProfile.AacM4a) }.exceptionOrNull()
    check(error is WinkTransfer.CodecUnavailable && !rejected.exists())
    val invalid = File(root, "invalid.wav").apply { writeText("invalid") }
    val failed = runCatching { desktop.compress(Media.Wav(invalid), rejected, LossyProfile.AacM4a) }.exceptionOrNull()
    check(failed is DesktopTransfer.TranscodeFailed && !rejected.exists())
}
