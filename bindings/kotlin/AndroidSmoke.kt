import dev.trywink.transfer.AndroidTransfer
import dev.trywink.transfer.LossyProfile
import dev.trywink.transfer.WinkTransfer
import dev.trywink.transfer.WinkTransfer.Media
import java.io.File

/** Run on an Android test target with the generated conformance input directory. */
fun main(args: Array<String>) {
    val input = File(args[0])
    val output = File(args[1]).apply { check(mkdir()) }
    val caps = AndroidTransfer.capabilities()
    println("jpeg=${caps.jpeg} aac=${caps.aac} h264=${caps.h264} hevc=${caps.hevc}")
    val cases = listOf(
        Media.Jpeg(File(input, "photo.jpg")) to LossyProfile.Jpeg,
        Media.Webp(File(input, "photo.webp")) to LossyProfile.Jpeg,
        Media.Heic(File(input, "photo.heic")) to LossyProfile.Jpeg,
        Media.Wav(File(input, "tone.wav")) to LossyProfile.AacM4a,
        Media.Wav(File(input, "stereo-10000000.wav")) to LossyProfile.AacM4a,
        Media.Mov(File(input, "h264-sound.mov")) to LossyProfile.H264Mp4,
        Media.Mov(File(input, "hevc-sound.mov")) to LossyProfile.H264Mp4,
        Media.Mov(File(input, "h264-sound.mov")) to LossyProfile.HevcMp4
    )
    for ((media, profile) in cases) {
        val name = "${media.main.name}-$profile"
        val file = File(output, "$name.wnkt")
        val packet = try {
            AndroidTransfer.compress(media, file, profile)
        } catch (e: WinkTransfer.CodecUnavailable) {
            if (profile != LossyProfile.HevcMp4 || caps.hevc) throw e
            check(!file.exists())
            println("HEVC unavailable on this device")
            continue
        }
        val restored = WinkTransfer.restore(packet, File(output, name))
        check(when (profile) {
            LossyProfile.Jpeg -> restored is Media.Jpeg
            LossyProfile.AacM4a -> restored is Media.Audio
            LossyProfile.H264Mp4, LossyProfile.HevcMp4 -> restored is Media.Video
        })
        check(restored.main.length() > 0 && restored.audio == null)
        println("$name restored")
    }
    val rejected = File(output, "rejected.wnkt")
    val error = runCatching {
        AndroidTransfer.compress(cases.first().first, rejected, LossyProfile.AacM4a)
    }.exceptionOrNull()
    check(error is WinkTransfer.CodecUnavailable && !rejected.exists())
}
