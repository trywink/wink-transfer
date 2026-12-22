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

    func testOutputLimit() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }

        // 1,036 bytes that restore 80 MiB of zeros: header, 20 times the same block, trailer.
        var data = try XCTUnwrap(Data(base64Encoded: "V05LVAIAAAAAAAAAAAAABQAAAAAAAAAAAAAAAGUcFpE="))
        let block = try XCTUnwrap(Data(base64Encoded:
            "V05LVAEDAAAAAAAADgAAAAAAAAAAAEAAAAAAAAAAAADFXIcfm///PwAkAOKxQHLvfwA="))
        for _ in 0..<20 { data.append(block) }
        data.append(try XCTUnwrap(Data(base64Encoded: "2eiUVQ==")))
        XCTAssertEqual(data.count, 1036)
        let packet = TransferPacket(file: root.appendingPathComponent("small.wnkt"))
        try data.write(to: packet.file)

        let total: Int64 = 80 * 1024 * 1024
        let directory = root.appendingPathComponent("result")
        for limit: Int64 in [0, 64 * 1024 * 1024, total - 1] {
            XCTAssertThrowsError(try WinkTransfer.restore(packet, to: directory, maxOutputBytes: limit)) {
                XCTAssertEqual($0 as? WinkError, .limitExceeded)
            }
        }
        XCTAssertThrowsError(try WinkTransfer.restore(packet, to: directory, maxOutputBytes: -1)) {
            XCTAssertEqual($0 as? WinkError, .invalidInput)
        }
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: root.path), ["small.wnkt"])
        guard case let .raw(file) = try WinkTransfer.restore(packet, to: directory, maxOutputBytes: total) else {
            return XCTFail("Expected raw file")
        }
        XCTAssertEqual(try file.resourceValues(forKeys: [.fileSizeKey]).fileSize, Int(total))
    }
}
