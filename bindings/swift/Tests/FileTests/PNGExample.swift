#if canImport(Testing) && canImport(ImageIO)
import Foundation
import ImageIO
import Testing
import WinkTransfer

@Test("Compress a PNG and restore every pixel")
func pngRoundTrip() throws {
    let files = FileManager.default
    let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try files.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? files.removeItem(at: root) }

    let image = try #require(Bundle.module.url(forResource: "Stripes", withExtension: "png"))

    let packet = try WinkTransfer.compress(.png(image), to: root.appendingPathComponent("image.wnkt"))
    let restored = try WinkTransfer.restore(packet, to: root.appendingPathComponent("restored"))

    guard case let .png(output, _) = restored else {
        Issue.record("Expected a PNG")
        return
    }
    let size = try packet.file.resourceValues(forKeys: [.fileSizeKey])
    let bytes = try #require(size.fileSize)
    let originalBytes = try Data(contentsOf: image).count
    #expect(bytes < originalBytes)
    #expect(try pixels(output) == pixels(image))
}

private let bounds = CGRect(x: 0, y: 0, width: 512, height: 256)

private func canvas() throws -> CGContext {
    try #require(CGContext(data: nil, width: 512, height: 256, bitsPerComponent: 8,
        bytesPerRow: 2048, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
}

// PNG encoders can represent identical pixels with different file bytes.
private func pixels(_ url: URL) throws -> Data {
    let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
    let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    try #require(image.width == 512 && image.height == 256)
    let context = try canvas()
    context.draw(image, in: bounds)
    return Data(bytes: try #require(context.data), count: context.bytesPerRow * context.height)
}
#endif
