#if canImport(AVFoundation) && canImport(ImageIO) && (os(macOS) || os(iOS))
import Foundation
import XCTest
import AVFoundation
import ImageIO
import UniformTypeIdentifiers
import WinkTransfer

@available(macOS 13, iOS 16, *)
final class LossyTests: XCTestCase {
    func testJPEG() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let source = root.appendingPathComponent("source.jpg")
        let context = try XCTUnwrap(CGContext(data: nil, width: 128, height: 128, bitsPerComponent: 8,
                                              bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        for x in 0..<128 {
            context.setFillColor(red: CGFloat(x % 7) / 7, green: 0.3, blue: 0.9, alpha: 1)
            context.fill(CGRect(x: x, y: 0, width: 1, height: 128))
        }
        let writer = try XCTUnwrap(CGImageDestinationCreateWithURL(source as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(writer, try XCTUnwrap(context.makeImage()), nil)
        XCTAssertTrue(CGImageDestinationFinalize(writer))
        let original = try Data(contentsOf: source)
        let file = root.appendingPathComponent("packet")
        do {
            _ = try await WinkTransfer.compressLossy(.jpeg(source), to: file, codec: .jpeg(quality: 2))
            XCTFail("Out-of-range quality")
        } catch ImagePreparationError.invalidQuality {}
        let packet = try await WinkTransfer.compressLossy(.jpeg(source), to: file, codec: .jpeg(quality: 0.2))
        guard case let .jpeg(url) = try WinkTransfer.restore(packet, to: root.appendingPathComponent("out")) else {
            return XCTFail("Expected JPEG")
        }
        let restored = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        XCTAssertEqual(CGImageSourceCreateImageAtIndex(restored, 0, nil)?.width, 128)
        XCTAssertNotEqual(try Data(contentsOf: url), original)
        XCTAssertEqual(try Data(contentsOf: source), original)
    }

    func testWAV() async throws {
        try await checkWAV(seconds: 1)
    }

    func testWAVWithAACPrimingAndPadding() async throws {
        // Five seconds can occupy 5.12 seconds of encoded AAC packets.
        try await checkWAV(seconds: 5)
    }

    private func checkWAV(seconds: Int) async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let source = root.appendingPathComponent("source.wav")
        do {
            let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1))
            let writer = try AVAudioFile(forWriting: source, settings: format.settings)
            let frames = AVAudioFrameCount(seconds * 48000)
            let pcm = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
            pcm.frameLength = frames
            let samples = try XCTUnwrap(pcm.floatChannelData)[0]
            for i in 0..<Int(frames) { samples[i] = 0.5 * sin(Float(i) * .pi / 50) }
            try writer.write(from: pcm)
        }
        let file = root.appendingPathComponent("packet")
        let packet = try await WinkTransfer.compressLossy(.wav(source), to: file, codec: .aac32)
        guard case let .audio(url, _) = try WinkTransfer.restore(packet, to: root.appendingPathComponent("out")) else {
            return XCTFail("Expected M4A")
        }
        let audio = try AVAudioFile(forReading: url)
        XCTAssertEqual(audio.fileFormat.sampleRate, 24000)
        XCTAssertEqual(audio.length, AVAudioFramePosition(seconds * 24000))
    }
}
#endif
