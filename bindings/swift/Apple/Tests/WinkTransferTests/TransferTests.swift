import Foundation
import XCTest
@testable import WinkTransferBridge
final class TransferTests: XCTestCase {
    func testTypedMedia() throws {
        let input = Data([1, 2, 3])
        let voice = Data(repeating: 7, count: 1000)
        let packet = try WinkTransfer.compress(.video(input, audio: voice))
        XCTAssertEqual(packet, try WinkTransfer.compress(kind: 3, input: input, audio: voice))
        guard case .video(let frame, let sound) = try WinkTransfer.restore(packet) else {
            return XCTFail("Expected video")
        }
        XCTAssertEqual(frame, input)
        XCTAssertEqual(sound, voice)
        let borrowed = try input.withUnsafeBytes { try WinkTransfer.compress(.raw($0)) }
        XCTAssertEqual(borrowed, try WinkTransfer.compress(.raw(input)))
        XCTAssertEqual(try WinkTransfer.compress(.png(input)), try WinkTransfer.compress(kind: 1, input: input))
    }
    func testBorrowedAndData() throws {
        let input = Data([1, 2, 3, 4])
        let packet = try WinkTransfer.compress(kind: 0, input: input)
        let borrowed = try input.withUnsafeBytes { try WinkTransfer.compress(kind: 0, borrowed: $0) }
        XCTAssertEqual(packet, borrowed)
        XCTAssertEqual(try WinkTransfer.decompress(packet).main, input)
    }
    func testOwnedOutputLifetime() throws {
        var retained: [Data] = []
        for size in [1, 4, 15, 16, 1024, 65536] {
            for iteration in 0..<32 {
                let expected = Data(repeating: UInt8(iteration), count: size)
                var packet: Data? = try WinkTransfer.compress(kind: 0, input: expected)
                let decoded = try WinkTransfer.decompress(packet!)
                packet = nil
                XCTAssertEqual(decoded.main, expected)
                var modified = decoded.main
                modified[0] ^= 0xff
                XCTAssertEqual(decoded.main, expected)
                retained.append(decoded.main)
            }
        }
        for (index, value) in retained.enumerated() {
            XCTAssertEqual(value.first, UInt8(index % 32))
        }
        retained.removeAll()
    }
    func testPaths() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let input = root.appendingPathComponent("main 🎬 café"), audio = root.appendingPathComponent("audio 🎵")
        let payload = Data(repeating: 65, count: 16384)
        try payload.write(to: input)
        try Data([1, 2, 3]).write(to: audio)
        for kind: UInt32 in [0, 2, 3] {
            let packet = root.appendingPathComponent("packet-\(kind)"), output = root.appendingPathComponent("out-\(kind)")
            try WinkTransfer.compress(kind: kind, input: input, audio: kind == 3 ? audio : nil, output: packet)
            let media: WinkTransfer.Media<URL> = kind == 3 ? .video(input, audio: audio) : kind == 2 ? .audio(input) : .raw(input)
            let measured = try WinkTransfer.packetSize(for: media)
            XCTAssertEqual(measured, Int64(try Data(contentsOf: packet).count))
            XCTAssertEqual(try WinkTransfer.decompress(packet, to: output), kind)
            XCTAssertEqual(try Data(contentsOf: output.appendingPathComponent("main")), payload)
            if kind == 3 { XCTAssertEqual(try Data(contentsOf: output.appendingPathComponent("audio")), Data([1, 2, 3])) }
            XCTAssertThrowsError(try WinkTransfer.compress(kind: kind, input: input, output: packet))
            XCTAssertThrowsError(try WinkTransfer.decompress(packet, to: output))
        }
        XCTAssertThrowsError(try WinkTransfer.compress(kind: 0, input: URL(string: "https://example.com/a")!, output: root.appendingPathComponent("bad")))
        XCTAssertThrowsError(try WinkTransfer.decompress(input, to: root.appendingPathComponent("corrupt")))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("corrupt").path))
    }
}
