#if canImport(AVFoundation) && canImport(ImageIO) && (os(macOS) || os(iOS))
import Foundation
import XCTest
import os
import AVFoundation
import ImageIO
import UniformTypeIdentifiers
import WinkTransfer

@available(macOS 13, iOS 16, *)
final class LossyTests: XCTestCase {
    func testNativeCapabilities() {
        let encoders = WinkTransfer.capabilities()
        XCTAssertTrue(encoders.jpeg)
        XCTAssertTrue(encoders.aac)
        print("Video encoders available: H.264 \(encoders.h264), HEVC \(encoders.hevc)")
    }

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
        try makeTone(at: source, seconds: seconds)
        let file = root.appendingPathComponent("packet")
        let packet = try await WinkTransfer.compressLossy(.wav(source), to: file, codec: .aac32)
        guard case let .audio(url) = try WinkTransfer.restore(packet, to: root.appendingPathComponent("out")) else {
            return XCTFail("Expected M4A")
        }
        let audio = try AVAudioFile(forReading: url)
        XCTAssertEqual(audio.fileFormat.sampleRate, 24000)
        XCTAssertEqual(audio.length, AVAudioFramePosition(seconds * 24000))
    }

    private func makeTone(at source: URL, seconds: Int) throws {
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1))
        let writer = try AVAudioFile(forWriting: source, settings: format.settings)
        let frames = AVAudioFrameCount(seconds * 48000)
        let pcm = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
        pcm.frameLength = frames
        let samples = try XCTUnwrap(pcm.floatChannelData)[0]
        for i in 0..<Int(frames) { samples[i] = 0.5 * sin(Float(i) * .pi / 50) }
        try writer.write(from: pcm)
    }

    func testVoiceRecording() async throws {
        try await checkRecording(expected: nil)
    }

    func testScreenRecording() async throws {
        try XCTSkipUnless(WinkTransfer.capabilities().hevc, "HEVC encoder unavailable")
        try await checkRecording(expected: kCMVideoCodecType_HEVC)
    }

    func testH264ScreenRecording() async throws {
        try XCTSkipUnless(WinkTransfer.capabilities().h264, "H.264 encoder unavailable")
        try await checkRecording(expected: kCMVideoCodecType_H264)
    }

    func testRecordingFailureStage() async throws {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        do {
            try await WinkTransfer.transcode(.h264900AAC16(missing), to: missing.appendingPathExtension("mp4"))
            XCTFail("Accepted missing input")
        } catch {
            XCTAssertEqual(RecordingFailureStage.classify(error), .input)
        }
        XCTAssertEqual(RecordingFailureStage.classify(PreparationError.encoding), .encoding)
        XCTAssertEqual(RecordingFailureStage.classify(PreparationError.invalidOutput), .validation)
        XCTAssertEqual(RecordingFailureStage.classify(CancellationError()), .cancelled)
    }

    func testNativeCauseAndCancellation() async throws {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let reports = OSAllocatedUnfairLock(initialState: [RecordingDiagnostic]())
        let record: @Sendable (RecordingDiagnostic) -> Void = { report in
            reports.withLock { $0.append(report) }
        }
        let output = missing.appendingPathExtension("mp4")
        do {
            try await WinkTransfer.transcode(.h264900AAC16(missing), to: output, diagnostics: record)
            XCTFail("Accepted missing source")
        } catch {
            XCTAssertEqual(error as? PreparationError, .invalidInput)
        }
        let diagnostic = try XCTUnwrap(reports.withLock { $0.first })
        XCTAssertEqual(diagnostic.operation, .inputAttributes)
        XCTAssertEqual(diagnostic.stage, .input)
        XCTAssertEqual(diagnostic.cause?.domain, NSCocoaErrorDomain)
        XCTAssertFalse(String(describing: diagnostic).contains(missing.lastPathComponent))
        XCTAssertFalse(String(reflecting: diagnostic).contains(missing.lastPathComponent))
        do {
            try await WinkTransfer.transcode(.aac16(missing), to: output, diagnostics: record)
            XCTFail("Accepted wrong output extension")
        } catch {
            XCTAssertEqual(error as? WinkError, .invalidPath)
        }
        XCTAssertEqual(reports.withLock { $0.last?.stage }, .output)
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await WinkTransfer.transcode(.h264900AAC16(missing), to: output, diagnostics: record)
        }
        do {
            try await task.value
            XCTFail("Ignored cancellation")
        } catch is CancellationError {}
        XCTAssertEqual(reports.withLock { $0.count }, 2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
    }

    private func checkRecording(expected: CMVideoCodecType?) async throws {
        let video = expected != nil
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let source = root.appendingPathComponent(video ? "source.mov" : "source.wav")
        if video { try await makeMovie(at: source) }
        else { try makeTone(at: source, seconds: 2) }
        let original = try Data(contentsOf: source)
        let file = root.appendingPathComponent(video ? "movie.mp4" : "voice.m4a")
        let conversion: RecordingConversion
        switch expected {
        case kCMVideoCodecType_H264: conversion = .h264900AAC16(source)
        case kCMVideoCodecType_HEVC: conversion = .hevc900AAC16(source)
        default: conversion = .aac16(source)
        }
        let converted = try await WinkTransfer.transcode(conversion, to: file)
        do {
            try await WinkTransfer.transcode(conversion, to: file)
            XCTFail("Overwrote existing output")
        } catch {
            XCTAssertEqual(RecordingFailureStage.classify(error), .output)
        }
        let packet = try WinkTransfer.compress(converted, to: root.appendingPathComponent("packet"))
        let restored = try WinkTransfer.restore(packet, to: root.appendingPathComponent("restored"))
        let result: URL
        switch restored {
        case let .video(url) where video: result = url
        case let .audio(url) where !video: result = url
        default: return XCTFail("Unexpected recording type")
        }
        XCTAssertEqual(try Data(contentsOf: result), try Data(contentsOf: file))
        XCTAssertEqual(try Data(contentsOf: source), original)
        let asset = AVURLAsset(url: file)
        let playable = try await asset.load(.isPlayable)
        XCTAssertTrue(playable)
        let audio = try await asset.loadTracks(withMediaType: .audio)
        let formats = try await XCTUnwrap(audio.first).load(.formatDescriptions)
        let format = try XCTUnwrap(formats.first)
        XCTAssertEqual(CMFormatDescriptionGetMediaSubType(format), kAudioFormatMPEG4AAC)
        let stream = try XCTUnwrap(CMAudioFormatDescriptionGetStreamBasicDescription(format)).pointee
        XCTAssertEqual(stream.mSampleRate, 16_000)
        XCTAssertEqual(stream.mChannelsPerFrame, 1)
        if let expected {
            let tracks = try await asset.loadTracks(withMediaType: .video)
            let formats = try await XCTUnwrap(tracks.first).load(.formatDescriptions)
            XCTAssertEqual(CMFormatDescriptionGetMediaSubType(try XCTUnwrap(formats.first)), expected)
        }
    }

    func testMOVToH264WithAAC() async throws {
        try XCTSkipUnless(WinkTransfer.capabilities().h264, "H.264 encoder unavailable")
        try await checkMovie(.h264900, expected: kCMVideoCodecType_H264)
    }

    func testMOVToHEVCWithAAC() async throws {
        try XCTSkipUnless(WinkTransfer.capabilities().hevc, "HEVC encoder unavailable")
        try await checkMovie(.hevc900, expected: kCMVideoCodecType_HEVC)
    }

    private func checkMovie(_ profile: LossyCodec, expected: CMVideoCodecType) async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let source = root.appendingPathComponent("source.mov")
        try await makeMovie(at: source)
        let before = try Data(contentsOf: source)
        let file = root.appendingPathComponent("packet")
        let packet = try await WinkTransfer.compressLossy(.mov(source), to: file, codec: profile)
        guard case let .video(url) = try WinkTransfer.restore(packet, to: root.appendingPathComponent("out")) else {
            return XCTFail("Expected MP4")
        }
        let movie = root.appendingPathComponent("restored.mp4")
        try fm.copyItem(at: url, to: movie)
        let asset = AVURLAsset(url: movie)
        for (type, codec) in [(AVMediaType.video, expected), (.audio, kAudioFormatMPEG4AAC)] {
            let tracks = try await asset.loadTracks(withMediaType: type)
            XCTAssertEqual(tracks.count, 1)
            let formats = try await XCTUnwrap(tracks.first).load(.formatDescriptions)
            XCTAssertEqual(CMFormatDescriptionGetMediaSubType(try XCTUnwrap(formats.first)), codec)
        }
        XCTAssertEqual(try Data(contentsOf: source), before)
    }

    // One second of changing grayscale frames and PCM audio in a QuickTime movie.
    private func makeMovie(at url: URL) async throws {
        let tone = url.deletingLastPathComponent().appendingPathComponent("tone.wav")
        try makeTone(at: tone, seconds: 1)
        let asset = AVURLAsset(url: tone)
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        let track = try XCTUnwrap(tracks.first)
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
        reader.add(output)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let formats = try await track.load(.formatDescriptions)
        let audio = AVAssetWriterInput(mediaType: .audio, outputSettings: nil, sourceFormatHint: formats.first)
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.jpeg, AVVideoWidthKey: 320, AVVideoHeightKey: 176
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: 320, kCVPixelBufferHeightKey as String: 176
        ])
        writer.add(video)
        writer.add(audio)
        guard writer.startWriting(), reader.startReading() else { throw PreparationError.pipeline }
        defer { if writer.status == .writing { writer.cancelWriting() } }
        writer.startSession(atSourceTime: .zero)
        let pool = try XCTUnwrap(adaptor.pixelBufferPool)
        let start = ContinuousClock.now
        var frame: Int64 = 0
        var finishedAudio = false
        while frame < 12 || !finishedAudio {
            guard writer.status == .writing, start.duration(to: .now) < .seconds(10) else {
                throw writer.error ?? PreparationError.pipeline
            }
            if frame < 12, video.isReadyForMoreMediaData {
                var buffer: CVPixelBuffer?
                XCTAssertEqual(CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer), kCVReturnSuccess)
                let image = try XCTUnwrap(buffer)
                CVPixelBufferLockBaseAddress(image, [])
                memset(CVPixelBufferGetBaseAddress(image), Int32(frame * 20), CVPixelBufferGetDataSize(image))
                CVPixelBufferUnlockBaseAddress(image, [])
                guard adaptor.append(image, withPresentationTime: CMTime(value: frame, timescale: 12)) else {
                    throw writer.error ?? PreparationError.pipeline
                }
                frame += 1
                if frame == 12 { video.markAsFinished() }
            }
            if !finishedAudio, audio.isReadyForMoreMediaData {
                if let sample = output.copyNextSampleBuffer() {
                    guard audio.append(sample) else { throw writer.error ?? PreparationError.pipeline }
                } else {
                    guard reader.status == .completed else { throw reader.error ?? PreparationError.pipeline }
                    audio.markAsFinished()
                    finishedAudio = true
                }
            }
            try await Task.sleep(for: .milliseconds(5))
        }
        writer.endSession(atSourceTime: CMTime(value: 1, timescale: 1))
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? PreparationError.pipeline }
    }
}
#endif
