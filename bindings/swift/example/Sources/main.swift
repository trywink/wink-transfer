import Foundation
import WinkTransfer

enum ExampleError: Error { case invalidFixture, unexpectedResult }

let files = FileManager.default
let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try files.createDirectory(at: root, withIntermediateDirectories: false)
defer { try? files.removeItem(at: root) }

// A one-pixel grayscale PNG with alpha. This format passes through unchanged.
let fixture = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
guard let png = Data(base64Encoded: fixture) else { throw ExampleError.invalidFixture }
let image = root.appendingPathComponent("source.png")
try png.write(to: image)

let packet = try WinkTransfer.compress(.png(image), to: root.appendingPathComponent("image.wnkt"))
let restored = try WinkTransfer.restore(packet, to: root.appendingPathComponent("restored"))
guard case let .png(file, _) = restored, files.contentsEqual(atPath: image.path, andPath: file.path) else {
    throw ExampleError.unexpectedResult
}
print("PNG OK")
