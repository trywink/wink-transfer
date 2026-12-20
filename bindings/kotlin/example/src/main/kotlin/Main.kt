import dev.trywink.transfer.WinkTransfer
import dev.trywink.transfer.WinkTransfer.Media
import java.io.File
import java.nio.file.Files
import java.util.Base64

fun main() {
    val directory = Files.createTempDirectory("wink-example-").toFile()
    try {
        // A one-pixel PNG fixture.
        val source = File(directory, "pixel.png")
        source.writeBytes(Base64.getDecoder().decode(
            "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
        ))
        val packet = WinkTransfer.compress(Media.Png(source), File(directory, "pixel.wnkt"))
        val restored = WinkTransfer.restore(packet, File(directory, "restored"))
        check(restored is Media.Png && restored.main.isFile)
        println("Restored PNG from a ${packet.file.length()}-byte packet")
    } finally {
        directory.deleteRecursively()
    }
}
