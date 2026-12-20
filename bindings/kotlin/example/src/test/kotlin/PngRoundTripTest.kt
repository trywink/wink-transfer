import dev.trywink.transfer.WinkTransfer
import dev.trywink.transfer.WinkTransfer.Media
import java.awt.image.BufferedImage
import java.io.File
import java.nio.file.Files
import javax.imageio.ImageIO
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertTrue

class PngRoundTripTest {
    @Test
    fun restoresPngPixels() {
        val directory = Files.createTempDirectory("wink-example-").toFile()
        try {
            val source = File(directory, "pixel.png")
            val image = BufferedImage(1, 1, BufferedImage.TYPE_INT_ARGB)
            image.setRGB(0, 0, 0x804080FF.toInt())
            assertTrue(ImageIO.write(image, "png", source))

            val packet = WinkTransfer.compress(Media.Png(source), File(directory, "pixel.wnkt"))
            val restored = WinkTransfer.restore(packet, File(directory, "restored"))

            assertIs<Media.Png<File>>(restored)
            val decoded = ImageIO.read(restored.main)
            assertEquals(image.width, decoded.width)
            assertEquals(image.height, decoded.height)
            assertEquals(image.getRGB(0, 0), decoded.getRGB(0, 0))
        } finally {
            directory.deleteRecursively()
        }
    }
}
