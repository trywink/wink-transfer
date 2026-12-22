import Foundation
import XCTest
@testable import WinkTransferBridge

final class SelectionTests: XCTestCase {
    // Plain 128 x 32 RGB8 and RGBA16 PNGs containing only IHDR, IDAT and IEND.
    private let rgb = Data(base64Encoded:
        "iVBORw0KGgoAAAANSUhEUgAAAIAAAAAgCAIAAABVQOdyAAAAeUlEQVR4Ae3WQQ0AIRAEwbWAFrTg3wq46AeV3H+S2Uwds/bxhQ1MmC36NeAAMQAO4AB//4QswAIswGskbABBCEJQOEDRCEIQgjgQNoAgBCEoHKBoBCEIQRwIG0AQghAUDlA0ghCEIA6EDSAIQQgKBygaQQhCEAfCBi5sHpCIp1sgLwAAAABJRU5ErkJggg==")!
    private let rgba = Data(base64Encoded:
        "iVBORw0KGgoAAAANSUhEUgAAAIAAAAAgEAYAAACKsqxmAAAAh0lEQVR4nO3UMQHAIADAMCzMAhawMAuzgH8HIGNHc+Xt1fHM9X77HJI9x98BJA2ApAGQNACSBkDSAEgaAEkDIGkAJA2ApAGQNACSBkDSAEgaAEkDIGkAJA2ApAGQbQ2ADGsAZFgDIMMaABnWAMiwBkCGNQAyrAGQYQ2ADGsAZFgDIMMaABn2AgV9MytPe9FBAAAAAElFTkSuQmCC")!

    func testNativeErrorsAreNamed() {
        let errors: [WinkError] = [.invalidInput, .limitExceeded, .unsupported, .invalidBuffer,
                                   .internalFailure, .io, .outputExists]
        for (index, error) in errors.enumerated() {
            XCTAssertThrowsError(try WinkTransfer.check(Int32(index + 1))) {
                XCTAssertEqual($0 as? WinkError, error)
            }
        }
    }

    func testPNGSelectionAndReceiver() throws {
        for (png, codec, peer, wire) in [(rgb, WinkTransfer.Codec.webPLossless, WinkTransfer.Receiver.webPLossless, UInt8(1)),
                                         (rgba, .deltaBrotli6, .deltaBrotli6, 2)] {
            let packet = try WinkTransfer.compress(.make(.png(png), codec: codec), receiver: peer)
            XCTAssertEqual(packet[5], wire)
            XCTAssertEqual(try WinkTransfer.compress(.png(png)), packet)
            XCTAssertEqual(try WinkTransfer.compress(.make(.png(png), codec: .default), receiver: peer), packet)
            let borrowed = try png.withUnsafeBytes { try WinkTransfer.compress(.make(.png($0), codec: codec), receiver: peer) }
            XCTAssertEqual(borrowed, packet)
            guard case .png(let recovered) = try WinkTransfer.restore(packet) else { return XCTFail("Expected PNG") }
            XCTAssertEqual(recovered.prefix(26), png.prefix(26)) // signature, dimensions, bit depth and color type
            let original = try WinkTransfer.compress(.make(.png(png), codec: .uncompressed))
            XCTAssertEqual(try WinkTransfer.compress(.png(png), receiver: .uncompressed), original)
            XCTAssertEqual(original[5], 0)
            XCTAssertEqual(try WinkTransfer.decompress(original).main, png)
            XCTAssertThrowsError(try WinkTransfer.compress(.make(.png(png), codec: codec), receiver: .uncompressed)) {
                XCTAssertEqual($0 as? WinkTransfer.CodecError, .codecUnavailable)
            }
        }
        XCTAssertThrowsError(try WinkTransfer.compress(.make(.png(rgb), codec: .deltaBrotli6))) {
            XCTAssertEqual($0 as? WinkTransfer.CodecError, .codecUnavailable)
        }
        XCTAssertThrowsError(try WinkTransfer.compress(.make(.png(rgba), codec: .webPLossless))) {
            XCTAssertEqual($0 as? WinkTransfer.CodecError, .codecUnavailable)
        }
    }

    func testAudioVideoAndNoGain() throws {
        let voice = Data(repeating: 44, count: 16_384)
        let movie = Data([13, 14, 15])
        let packet = try WinkTransfer.compress(.make(.video(movie, audio: voice), codec: .brotli9), receiver: [.brotli9])
        XCTAssertEqual(packet[5], 3)
        let borrowed = try movie.withUnsafeBytes { main in
            try voice.withUnsafeBytes { audio in
                try WinkTransfer.compress(.make(.video(main, audio: audio), codec: .brotli9))
            }
        }
        XCTAssertEqual(packet, borrowed)
        guard case .video(let frame, let sound) = try WinkTransfer.restore(packet) else { return XCTFail("Expected video") }
        XCTAssertEqual(frame, movie)
        XCTAssertEqual(sound, voice)
        let audio = try WinkTransfer.compress(.make(.audio(voice), codec: .brotli9))
        XCTAssertEqual(audio[5], 3)
        XCTAssertEqual(try WinkTransfer.decompress(audio).main, voice)
        XCTAssertEqual(try WinkTransfer.compress(.audio(voice), receiver: [.uncompressed, .webPLossless])[5], 0)
        XCTAssertEqual(try WinkTransfer.compress(.make(.video(movie), codec: .uncompressed))[5], 0)
        XCTAssertEqual(try WinkTransfer.compress(.make(.raw(movie), codec: .default))[5], 0)
        for codec in [WinkTransfer.Codec.default, .brotli9] {
            let raw = try WinkTransfer.compress(.make(.raw(voice), codec: codec))
            XCTAssertEqual(raw[5], 3)
            guard case .raw(let restored) = try WinkTransfer.restore(raw) else { return XCTFail("Expected raw") }
            XCTAssertEqual(restored, voice)
        }
        XCTAssertThrowsError(try WinkTransfer.compress(.raw(movie), receiver: [])) {
            XCTAssertEqual($0 as? WinkTransfer.CodecError, .codecUnavailable)
        }
        XCTAssertThrowsError(try WinkTransfer.compress(.video(movie), receiver: [.brotli9])) {
            XCTAssertEqual($0 as? WinkTransfer.CodecError, .codecUnavailable)
        }
        XCTAssertThrowsError(try WinkTransfer.compress(.make(.audio(movie), codec: .brotli9))) {
            XCTAssertEqual($0 as? WinkTransfer.CodecError, .noGain)
        }
        XCTAssertEqual(try WinkTransfer.compress(.make(.audio(movie), codec: .default))[5], 0)
    }

    func testFileSizeMatchesSelectionAndErrorsLeaveNoPacket() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let source = root.appendingPathComponent("source 🎬")
        let voice = root.appendingPathComponent("voice")
        let tiny = root.appendingPathComponent("tiny")
        try rgb.write(to: source)
        try Data(repeating: 56, count: 4096).write(to: voice)
        try Data([1]).write(to: tiny)
        let cases: [(WinkTransfer.Selection<URL>, WinkTransfer.Receiver, UInt8)] = [
            (try .make(.png(source), codec: .webPLossless), [.webPLossless], 1),
            (try .make(.png(source), codec: .default), [.uncompressed], 0),
            (try .make(.video(source, audio: voice), codec: .brotli9), [.brotli9], 3),
            (try .make(.audio(voice), codec: .uncompressed), [.uncompressed], 0)
        ]
        for (item, receiver, wire) in cases {
            let packet = root.appendingPathComponent(UUID().uuidString)
            let size = try WinkTransfer.packetSize(for: item, receiver: receiver)
            XCTAssertFalse(fm.fileExists(atPath: packet.path))
            try WinkTransfer.compress(item, to: packet, receiver: receiver)
            let data = try Data(contentsOf: packet)
            XCTAssertEqual(Int64(data.count), size)
            XCTAssertEqual(data[5], wire)
            XCTAssertThrowsError(try WinkTransfer.compress(item, to: packet, receiver: receiver)) {
                XCTAssertEqual($0 as? WinkError, .outputExists)
            }
            XCTAssertEqual(try Data(contentsOf: packet), data)
        }
        XCTAssertEqual(try WinkTransfer.packetSize(for: .png(source), receiver: .uncompressed), Int64(rgb.count + 36))
        let failed = root.appendingPathComponent("failed")
        for (item, error) in [(try WinkTransfer.Selection<URL>.make(.png(source), codec: .deltaBrotli6), WinkTransfer.CodecError.codecUnavailable),
                              (try .make(.audio(tiny), codec: .brotli9), .noGain)] {
            XCTAssertThrowsError(try WinkTransfer.packetSize(for: item)) { XCTAssertEqual($0 as? WinkTransfer.CodecError, error) }
            XCTAssertThrowsError(try WinkTransfer.compress(item, to: failed)) { XCTAssertEqual($0 as? WinkTransfer.CodecError, error) }
            XCTAssertFalse(fm.fileExists(atPath: failed.path))
        }
        XCTAssertEqual(try Data(contentsOf: source), rgb)
    }
}
