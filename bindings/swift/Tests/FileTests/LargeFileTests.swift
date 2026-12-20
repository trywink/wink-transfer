#if canImport(CryptoKit)
import CryptoKit
#endif
import Foundation
import XCTest
import WinkTransfer

@available(iOS 13.4, *)
final class LargeFileTests: XCTestCase {
    func testWAVPast64MiB() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }

        // Cross-platform transport fixture. No audio decoding is involved.
        let source = root.appendingPathComponent("source.wav")
        let chunk = Data(repeating: 42, count: 65536)
        let total = 64 * 1024 * 1024 + 1
        XCTAssertTrue(fm.createFile(atPath: source.path, contents: nil))
        do {
            let writer = try FileHandle(forWritingTo: source)
            defer { try? writer.close() }
            for _ in 0..<(total / chunk.count) { try writer.write(contentsOf: chunk) }
            try writer.write(contentsOf: chunk.prefix(1))
        }

        let media = Media.wav(source)
        let size = try WinkTransfer.packetSize(for: media)
        let packet = try WinkTransfer.compress(media, to: root.appendingPathComponent("wave.wnkt"))
        let reader = try FileHandle(forReadingFrom: packet.file)
        defer { try? reader.close() }
        #if canImport(CryptoKit)
        var hash = SHA256()
        #endif
        var bytes = 0
        while let block = try reader.read(upToCount: chunk.count), !block.isEmpty {
            if bytes == 0 { XCTAssertEqual(block.prefix(5), Data([87, 78, 75, 84, 2])) }
            #if canImport(CryptoKit)
            hash.update(data: block)
            #endif
            bytes += block.count
        }
        XCTAssertEqual(Int64(bytes), size)
        XCTAssertEqual(bytes, 889)
        #if canImport(CryptoKit)
        let digest = hash.finalize().map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(digest, "f66e05662c1b9169cd0d20e1d5ea7a7ab12fb294a8c083595f0322f31ca2019d")
        print("WAV 67108865 packet SHA256 \(digest), \(bytes) bytes")
        #endif

        let result = try WinkTransfer.restore(packet, to: root.appendingPathComponent("result"))
        guard case let .wav(restored) = result else { return XCTFail("Expected WAV") }
        let output = try FileHandle(forReadingFrom: restored)
        defer { try? output.close() }
        var count = 0
        while let block = try output.read(upToCount: chunk.count), !block.isEmpty {
            XCTAssertEqual(block, chunk.prefix(block.count))
            count += block.count
        }
        XCTAssertEqual(count, total)
    }
}
