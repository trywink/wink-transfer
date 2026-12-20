#if canImport(AVFoundation) && (os(macOS) || os(iOS))
import Foundation
import XCTest
import AVFoundation
@testable import WinkTransferBridge

@available(macOS 13, iOS 16, *)
final class NativeMediaTests: XCTestCase {
    // One second of synthetic, mono, 16-bit PCM. No microphone or external fixtures.
    private func makeVoice(at url: URL) throws {
        var wave = Data()
        func field<T: FixedWidthInteger>(_ number: T) {
            var value = number.littleEndian
            withUnsafeBytes(of: &value) { wave.append(contentsOf: $0) }
        }
        wave.append(contentsOf: "RIFF".utf8)
        field(UInt32(36 + 48_000 * 2))
        wave.append(contentsOf: "WAVEfmt ".utf8)
        field(UInt32(16))
        field(UInt16(1))
        field(UInt16(1))
        field(UInt32(48_000))
        field(UInt32(96_000))
        field(UInt16(2))
        field(UInt16(16))
        wave.append(contentsOf: "data".utf8)
        field(UInt32(96_000))
        for index in 0..<48_000 {
            field(Int16(10_000 * sin(Double(index) * .pi / 50)))
        }
        try wave.write(to: url)
    }

    private func makeSilentVideo(at url: URL, width: Int = 320, height: Int = 176,
                                 transform: CGAffineTransform = .identity, jpeg: Bool = false) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: jpeg ? .mov : .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: jpeg ? AVVideoCodecType.jpeg : .h264,
            AVVideoWidthKey: width, AVVideoHeightKey: height
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height
        ])
        input.transform = transform
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? WinkTransfer.PreparationError.pipeline }
        defer { if writer.status == .writing { writer.cancelWriting() } }
        writer.startSession(atSourceTime: .zero)
        let pool = try XCTUnwrap(adaptor.pixelBufferPool)
        let start = ContinuousClock.now
        for frame in 0..<12 {
            while !input.isReadyForMoreMediaData {
                guard writer.status == .writing, start.duration(to: .now) < .seconds(10) else {
                    throw writer.error ?? WinkTransfer.PreparationError.pipeline
                }
                try await Task.sleep(for: .milliseconds(5))
            }
            var buffer: CVPixelBuffer?
            XCTAssertEqual(CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer), kCVReturnSuccess)
            let image = try XCTUnwrap(buffer)
            CVPixelBufferLockBaseAddress(image, [])
            memset(CVPixelBufferGetBaseAddress(image), Int32(frame * 20), CVPixelBufferGetDataSize(image))
            CVPixelBufferUnlockBaseAddress(image, [])
            guard adaptor.append(image, withPresentationTime: CMTime(value: Int64(frame), timescale: 12)) else {
                throw writer.error ?? WinkTransfer.PreparationError.pipeline
            }
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(value: 1, timescale: 1))
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? WinkTransfer.PreparationError.pipeline }
    }

    func testNativeSilentVideoNeedsOnlyHEVC() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let source = root.appendingPathComponent("silent.mp4")
        try await makeSilentVideo(at: source)
        let before = try Data(contentsOf: source)
        for profile in [WinkTransfer.NativeVideoCodec.hevc900, .hevc900GOP5] {
            let output = root.appendingPathComponent(UUID().uuidString + ".mp4")
            try await WinkTransfer.compress(native: .video(source, codec: profile, audio: .aac32),
                                            to: output, receiver: .hevc)
            let asset = AVURLAsset(url: output)
            let audio = try await asset.loadTracks(withMediaType: .audio)
            let video = try await asset.loadTracks(withMediaType: .video)
            let duration = try await asset.load(.duration)
            XCTAssertTrue(audio.isEmpty)
            XCTAssertEqual(video.count, 1)
            XCTAssertEqual(duration.seconds, 1, accuracy: 0.1)
            let descriptions = try await XCTUnwrap(video.first).load(.formatDescriptions)
            XCTAssertEqual(CMFormatDescriptionGetMediaSubType(try XCTUnwrap(descriptions.first)), kCMVideoCodecType_HEVC)
        }
        XCTAssertEqual(try Data(contentsOf: source), before)
    }

    func testNativeRotationAndGeometry() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let source = root.appendingPathComponent("portrait.mp4")
        let transform = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 176, ty: 0)
        try await makeSilentVideo(at: source, transform: transform)
        let before = try Data(contentsOf: source)
        for profile in [WinkTransfer.NativeVideoCodec.default, .hevc900, .hevc900GOP5] {
            let output = root.appendingPathComponent(UUID().uuidString + ".mp4")
            try await WinkTransfer.compress(native: .video(source, codec: profile), to: output)
            let tracks = try await AVURLAsset(url: output).loadTracks(withMediaType: .video)
            let track = try XCTUnwrap(tracks.first)
            let size = try await track.load(.naturalSize)
            let rotation = try await track.load(.preferredTransform)
            XCTAssertEqual(size, CGSize(width: 320, height: 176))
            XCTAssertEqual(rotation, transform)
        }
        XCTAssertEqual(try Data(contentsOf: source), before)
    }

    func testNativeOddDimensionsAreRejectedWithoutCropping() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        // Motion JPEG can represent an odd coded size without 4:2:0 rounding.
        for (width, height) in [(321, 177), (321, 176), (320, 177)] {
            let source = root.appendingPathComponent(UUID().uuidString + ".mov")
            try await makeSilentVideo(at: source, width: width, height: height, jpeg: true)
            let tracks = try await AVURLAsset(url: source).loadTracks(withMediaType: .video)
            let size = try await XCTUnwrap(tracks.first).load(.naturalSize)
            XCTAssertEqual(size, CGSize(width: width, height: height))
            let before = try Data(contentsOf: source)
            for profile in [WinkTransfer.NativeVideoCodec.default, .hevc900, .hevc900GOP5] {
                let output = root.appendingPathComponent(UUID().uuidString + ".mp4")
                do {
                    try await WinkTransfer.compress(native: .video(source, codec: profile), to: output)
                    XCTFail("Accepted an unrepresentable size")
                } catch { XCTAssertEqual(error as? WinkTransfer.PreparationError, .unsupportedDimensions) }
                XCTAssertFalse(fm.fileExists(atPath: output.path))
            }
            XCTAssertEqual(try Data(contentsOf: source), before)
        }
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: root.path).count, 3)
    }

    func testNativeInputFailureDoesNotExposeAPath() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let source = root.appendingPathComponent("personal-recording.mp4")
        let target = root.appendingPathComponent("prepared.mp4")
        try Data([42, 0, 0, 0]).write(to: source)
        do {
            try await WinkTransfer.compress(native: .video(source), to: target)
            XCTFail("Accepted invalid media")
        } catch {
            XCTAssertEqual(error as? WinkTransfer.PreparationError, .invalidInput)
            XCTAssertFalse(String(describing: error).contains(source.lastPathComponent))
        }
        XCTAssertFalse(fm.fileExists(atPath: target.path))
    }

    func testNativeVoiceIsPlayablePrivateAndNeverOverwritten() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let source = root.appendingPathComponent("voice.wav")
        try makeVoice(at: source)
        let before = try Data(contentsOf: source)
        for (profile, rate) in [(WinkTransfer.NativeAudioCodec.default, 16_000), (.aac16, 16_000), (.aac32, 24_000)] {
            let output = root.appendingPathComponent(UUID().uuidString + ".m4a")
            try await WinkTransfer.compress(native: .audio(source, codec: profile), to: output, receiver: .aac)
            let data = try Data(contentsOf: output)
            XCTAssertFalse(data.starts(with: "WNKT".utf8))
            let attributes = try fm.attributesOfItem(atPath: output.path)
            XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, 0o600)
            let asset = AVURLAsset(url: output)
            let audio = try await asset.loadTracks(withMediaType: .audio)
            let video = try await asset.loadTracks(withMediaType: .video)
            let duration = try await asset.load(.duration)
            XCTAssertEqual(duration.seconds, 1, accuracy: 0.25)
            XCTAssertTrue(video.isEmpty)
            XCTAssertEqual(audio.count, 1)
            let descriptions = try await XCTUnwrap(audio.first).load(.formatDescriptions)
            let description = try XCTUnwrap(CMAudioFormatDescriptionGetStreamBasicDescription(XCTUnwrap(descriptions.first)))
            XCTAssertEqual(description.pointee.mFormatID, kAudioFormatMPEG4AAC)
            XCTAssertEqual(description.pointee.mSampleRate, Double(rate))
            XCTAssertEqual(description.pointee.mChannelsPerFrame, 1)
            do {
                try await WinkTransfer.compress(native: .audio(source), to: output)
                XCTFail("Replaced output")
            } catch {
                XCTAssertEqual(error as? WinkError, .outputExists)
            }
            XCTAssertEqual(try Data(contentsOf: output), data)
            let packet = try WinkTransfer.compress(.audio(data))
            XCTAssertEqual(try WinkTransfer.decompress(packet).main, data)
        }
        XCTAssertEqual(try Data(contentsOf: source), before)
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: root.path).count, 4)
    }

    func testNativeReceiverAndTrackValidation() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let source = root.appendingPathComponent("voice.wav")
        try makeVoice(at: source)
        let voice = root.appendingPathComponent("voice.m4a")
        let movie = root.appendingPathComponent("video.mp4")
        do {
            try await WinkTransfer.compress(native: .audio(source), to: voice, receiver: .hevc)
            XCTFail("Receiver lacks AAC")
        } catch { XCTAssertEqual(error as? WinkTransfer.CodecError, .codecUnavailable) }
        do {
            try await WinkTransfer.compress(native: .video(source), to: movie, receiver: .aac)
            XCTFail("Receiver lacks HEVC")
        } catch { XCTAssertEqual(error as? WinkTransfer.CodecError, .codecUnavailable) }
        do {
            try await WinkTransfer.compress(native: .video(source, codec: .hevc900GOP5), to: movie)
            XCTFail("Missing video track")
        } catch { XCTAssertEqual(error as? WinkTransfer.PreparationError, .unsupportedTracks) }
        do {
            try await WinkTransfer.compress(native: .audio(source), to: movie)
            XCTFail("Wrong container")
        } catch { XCTAssertEqual(error as? WinkError, .invalidPath) }
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: root.path), ["voice.wav"])
    }
}
#endif
