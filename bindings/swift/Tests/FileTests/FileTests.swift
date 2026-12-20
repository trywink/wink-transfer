import Foundation
import XCTest
import WinkTransfer

final class FileTests: XCTestCase {
    func testRoundTrip() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let source = root.appendingPathComponent("movie")
        let voice = root.appendingPathComponent("voice")
        try Data([1, 2, 3]).write(to: source)
        try Data(repeating: 8, count: 4096).write(to: voice)
        let media = Media.videoWithAudio(source, audio: voice)
        let file = root.appendingPathComponent("packet")
        let packet = try WinkTransfer.compress(media, to: file, codec: .brotli9)
        XCTAssertEqual(packet, TransferPacket(file: file))
        XCTAssertEqual(try WinkTransfer.packetSize(for: media, codec: .brotli9), try Int64(Data(contentsOf: file).count))
        XCTAssertThrowsError(try WinkTransfer.compress(media, to: file, codec: .brotli9))
        let directory = root.appendingPathComponent("out")
        guard case let .videoWithAudio(video, audio) = try WinkTransfer.restore(packet, to: directory) else {
            return XCTFail("Missing audio")
        }
        XCTAssertEqual(try Data(contentsOf: source), try Data(contentsOf: video))
        XCTAssertEqual(try Data(contentsOf: voice), try Data(contentsOf: audio))
        XCTAssertThrowsError(try WinkTransfer.restore(packet, to: directory))
    }
}

extension FileTests {
    func testSeparateCodec() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let source = root.appendingPathComponent("source.png")
        let file = root.appendingPathComponent("packet")
        let rgb = try XCTUnwrap(Data(base64Encoded:
            "iVBORw0KGgoAAAANSUhEUgAAAIAAAAAgCAIAAABVQOdyAAAAeUlEQVR4Ae3WQQ0AIRAEwbWAFrTg3wq46AeV3H+S2Uwds/bxhQ1MmC36NeAAMQAO4AB//4QswAIswGskbABBCEJQOEDRCEIQgjgQNoAgBCEoHKBoBCEIQRwIG0AQghAUDlA0ghCEIA6EDSAIQQgKBygaQQhCEAfCBi5sHpCIp1sgLwAAAABJRU5ErkJggg=="))
        try rgb.write(to: source)
        let size = try WinkTransfer.packetSize(for: .png(source), codec: .webPLossless)
        XCTAssertEqual(try WinkTransfer.packetSize(for: .png(source)),
                       try WinkTransfer.packetSize(for: .png(source), codec: .default))
        let packet = try WinkTransfer.compress(.png(source), to: file, codec: .webPLossless)
        let data = try Data(contentsOf: packet.file)
        XCTAssertEqual(Int64(data.count), size)
        XCTAssertEqual(data[5], 1)
        XCTAssertThrowsError(try WinkTransfer.packetSize(for: .png(source), codec: .brotli9)) {
            XCTAssertEqual($0 as? CodecError, .codecUnavailable)
        }
    }

    func testWholeFileCodecs() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let source = root.appendingPathComponent("source")
        let payload = Data(repeating: 7, count: 8192)
        try payload.write(to: source)
        let inputs: [Media] = [.jpeg(source), .heic(source), .webp(source), .wav(source), .mov(source)]
        for (index, media) in inputs.enumerated() {
            let invalid = root.appendingPathComponent("invalid")
            XCTAssertThrowsError(try WinkTransfer.compress(media, to: invalid, codec: .webPLossless)) {
                XCTAssertEqual($0 as? CodecError, .codecUnavailable)
            }
            XCTAssertFalse(fm.fileExists(atPath: invalid.path))
            for codec in [Codec.default, .uncompressed, .brotli9] {
                let file = root.appendingPathComponent(UUID().uuidString)
                let size = try WinkTransfer.packetSize(for: media, codec: codec)
                let packet = try WinkTransfer.compress(media, to: file, codec: codec)
                let data = try Data(contentsOf: packet.file)
                XCTAssertEqual(Int64(data.count), size)
                XCTAssertEqual(data[8], UInt8(index + 4))
                XCTAssertEqual(data[5], codec == .uncompressed ? 0 : 3)
                let out = root.appendingPathComponent(UUID().uuidString)
                let restored = try WinkTransfer.restore(packet, to: out)
                switch (media, restored) {
                case let (.jpeg, .jpeg(url)), let (.heic, .heic(url)), let (.webp, .webp(url)),
                     let (.wav, .wav(url)), let (.mov, .mov(url)):
                    XCTAssertEqual(try Data(contentsOf: url), payload)
                default: XCTFail("Restored file has the wrong type")
                }
            }
        }
    }
}
