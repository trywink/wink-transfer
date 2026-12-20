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
        let media = Media.videoWithAudio(source, audio: voice, codec: .brotli9)
        let file = root.appendingPathComponent("packet")
        let packet = try WinkTransfer.compress(media, to: file)
        XCTAssertEqual(packet, TransferPacket(file: file))
        XCTAssertEqual(try WinkTransfer.packetSize(for: media), try Int64(Data(contentsOf: file).count))
        XCTAssertThrowsError(try WinkTransfer.compress(media, to: file))
        let directory = root.appendingPathComponent("out")
        guard case let .videoWithAudio(video, audio, _) = try WinkTransfer.restore(packet, to: directory) else {
            return XCTFail("Missing audio")
        }
        XCTAssertEqual(try Data(contentsOf: source), try Data(contentsOf: video))
        XCTAssertEqual(try Data(contentsOf: voice), try Data(contentsOf: audio))
        XCTAssertThrowsError(try WinkTransfer.restore(packet, to: directory))
    }
}
