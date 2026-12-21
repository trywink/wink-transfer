import dev.trywink.transfer.WinkTransfer
import dev.trywink.transfer.WinkTransfer.Media
import dev.trywink.transfer.WinkTransfer.TransferPacket
import dev.trywink.transfer.WinkTransfer.Codec
import java.io.File

private fun component(name: String): String {
    require(name.isNotEmpty() && name != "." && name != ".." && '/' !in name && '\\' !in name)
    return name
}

private fun File.ensureDirectory(): File = apply { check(isDirectory || mkdirs()) { "Cannot create $this" } }

fun main(args: Array<String>) {
    require(args.size == 3 && args[1] in listOf("encode", "decode")) { "Expected ROOT encode|decode ID" }
    val root = File(args[0])
    require(root.isAbsolute)
    val encode = args[1] == "encode"
    val id = component(args[2])
    val input = File(root, "input")
    val packets = File(root, "packets")
    val senders = if (encode) listOf(File(packets, id).ensureDirectory())
        else packets.listFiles().orEmpty().filter { it.isDirectory && !it.isHidden }.sortedBy { it.name }
    check(senders.isNotEmpty()) { "No senders in $packets" }

    val cases = File(input, "cases.tsv").readLines().filter { it.isNotBlank() }
    check(cases.isNotEmpty()) { "Empty corpus" }
    for (line in cases) {
        val fields = line.split('\t')
        require(fields.size in 4..5) { "Unexpected fields in $line" }
        val codec = when (fields.getOrNull(4)) {
            null -> Codec.Default
            "uncompressed" -> Codec.Uncompressed
            "webp" -> Codec.WebPLossless
            "delta" -> Codec.DeltaBrotli6
            "brotli" -> Codec.Brotli9
            "png-exact" -> Codec.PngExact
            "delta-pcm" -> Codec.DeltaPcm
            else -> error("Unknown codec in $line")
        }
        val (caseId, kind, filename, sidecar) = fields
        val main = File(input, component(filename))
        val audio = if (sidecar == "-") null else File(input, component(sidecar))
        require(audio == null || kind == "video")
        val media = when (kind) {
            "png" -> Media.Png(main)
            "jpeg" -> Media.Jpeg(main)
            "heic" -> Media.Heic(main)
            "webp" -> Media.Webp(main)
            "wav" -> Media.Wav(main)
            "audio" -> Media.Audio(main)
            "video" -> Media.Video(main, audio)
            "mov" -> Media.Mov(main)
            else -> error("Unknown kind $kind")
        }
        for (sender in senders) {
            val packet = File(sender, "${component(caseId)}.wnkt")
            if (encode) {
                val encoded = WinkTransfer.compress(media, packet, codec)
                check(encoded.file == packet && packet.length() > 0) { "Missing $packet" }
            } else {
                val parent = File(root, "restored/$id/${sender.name}").ensureDirectory()
                val output = File(parent, caseId)
                val restored = WinkTransfer.restore(TransferPacket(packet), output)
                check(restored.javaClass == media.javaClass) { "$packet did not restore as $kind" }
                check(restored.main == File(output, "main") && restored.main.isFile)
                val track = File(output, "audio")
                check(track.isFile == (audio != null) && restored.audio == audio?.let { track }) {
                    "Unexpected audio layout for $packet"
                }
            }
        }
    }
    println("$id ${args[1]} passed: ${cases.size} cases × ${senders.size} senders")
}
