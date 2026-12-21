#if canImport(AVFoundation) && (os(macOS) || os(iOS))
import Foundation
import Darwin
@preconcurrency import AVFoundation

/// The individual step at which a recording conversion failed.
public enum RecordingOperation: Sendable, Equatable {
    case inputPath, outputPath, inputAttributes, destination
    case inputAsset, inputVideoTracks, inputAudioTracks, validateTracks
    case inputDuration, inputGeometry, inputRange, staging
    case createReader, createWriter, configureTracks, pipeline
    case validate, permissions, publish, startWriting
    case startReading, deadline, writerStatus, readerStatus
    case append, readSample, noProgress, finishReading
    case finishDeadline, finishWriting, validateDuration, validateSamples
    case validateTimeline, validateGeometry, validateVideo, validateAudio
}

@available(macOS 13, iOS 16, *)
extension WinkTransfer {
    /// Playback capabilities, independent of the WNKT packet transforms.
    package enum NativeReceiver: Sendable {
        case hevc, h264, aac, all

        func contains(_ codec: NativeReceiver) -> Bool {
            self == .all || self == codec
        }
    }

    package enum NativeVideoCodec: Sendable {
        /// Select the standard 900 kbit/s HEVC profile.
        case `default`, hevc900
        /// Experimental 900 kbit/s HEVC with a five-second maximum keyframe interval.
        case hevc900GOP5
        case h264900

        fileprivate var encoder: AVVideoCodecType { self == .h264900 ? .h264 : .hevc }
        fileprivate var subtype: CMVideoCodecType {
            self == .h264900 ? kCMVideoCodecType_H264 : kCMVideoCodecType_HEVC
        }
    }

    package enum NativeAudioCodec: Sendable {
        /// Select the standard 16 kbit/s mono AAC profile.
        case `default`, aac16
        /// Mono AAC at 32 kbit/s and 24 kHz.
        case aac32

        fileprivate var rate: Int { self == .aac32 ? 24_000 : 16_000 }
        fileprivate var bitRate: Int { self == .aac32 ? 32_000 : 16_000 }
    }

    package enum NativeMedia: Sendable {
        /// One video track and at most one audio track. Silent input stays silent.
        case video(URL, codec: NativeVideoCodec = .default, audio: NativeAudioCodec = .default)
        /// One audio track without video.
        case audio(URL, codec: NativeAudioCodec = .default)
    }

    public enum PreparationError: Error, Equatable {
        case invalidInput, unsupportedTracks, unsupportedDimensions
        case decoding, encoding, pipeline, invalidOutput, outputIO
    }

    private struct NativeFailure: Error {
        let operation: RecordingOperation
        let mapped: Error
        let cause: Error?

        init(_ operation: RecordingOperation, _ mapped: Error, _ cause: Error?) {
            self.operation = operation
            self.mapped = mapped
            self.cause = cause
        }
    }

    /// Transcode a local recording to a new MP4 or M4A. This lossy operation
    /// leaves the source intact. The caller decides whether to use the result.
    package static func compress(native media: NativeMedia, to output: URL,
                                receiver: NativeReceiver = .all,
                                diagnostics: (@Sendable (RecordingOperation, Error, NSError?) -> Void)? = nil) async throws {
        try Task.checkCancellation()
        let input: URL
        let video: NativeVideoCodec?
        let audio: NativeAudioCodec
        switch media {
        case let .video(url, profile, sound):
            guard receiver.contains(profile == .h264900 ? .h264 : .hevc) else { throw CodecError.codecUnavailable }
            (input, video, audio) = (url, profile, sound)
        case let .audio(url, sound):
            guard receiver.contains(.aac) else { throw CodecError.codecUnavailable }
            (input, video, audio) = (url, nil, sound)
        }
        let suffix = video == nil ? "m4a" : "mp4"
        let fm = FileManager.default
        var operation: RecordingOperation = .inputPath
        var failure = PreparationError.invalidInput
        do {
            _ = try pathBytes(input)
            operation = .outputPath
            _ = try pathBytes(output)
            guard output.pathExtension.lowercased() == suffix,
                  input.standardizedFileURL != output.standardizedFileURL else { throw WinkError.invalidPath }
            operation = .inputAttributes
            let attributes = try fm.attributesOfItem(atPath: input.path)
            guard attributes[.type] as? FileAttributeType == .typeRegular,
                  (attributes[.size] as? NSNumber)?.int64Value ?? 0 > 0 else { throw PreparationError.invalidInput }
            operation = .destination
            guard !fm.fileExists(atPath: output.path) else { throw WinkError.outputExists }
            operation = .inputAsset
            let asset = AVURLAsset(url: input, options: [
                AVURLAssetReferenceRestrictionsKey: AVAssetReferenceRestrictions.forbidAll.rawValue,
                AVURLAssetPreferPreciseDurationAndTimingKey: true
            ])
            operation = .inputVideoTracks
            let videos = try await asset.loadTracks(withMediaType: .video)
            operation = .inputAudioTracks
            let audios = try await asset.loadTracks(withMediaType: .audio)
            operation = .validateTracks
            guard videos.count == (video == nil ? 0 : 1),
                  video == nil ? audios.count == 1 : audios.count <= 1 else { throw PreparationError.unsupportedTracks }
            guard audios.isEmpty || receiver.contains(.aac) else { throw CodecError.codecUnavailable }
            operation = .inputDuration
            let duration = try await asset.load(.duration)
            guard duration.seconds.isFinite, duration.seconds > 0 else { throw PreparationError.invalidInput }
            operation = .inputGeometry
            let geometry: VideoGeometry?
            if let source = videos.first {
                geometry = try await VideoGeometry(source)
            } else {
                geometry = nil
            }
            operation = .inputRange
            let videoRange = try await videos.first?.load(.timeRange)
            let audioRange = try await audios.first?.load(.timeRange)
            for range in [videoRange, audioRange].compactMap({ $0 }) {
                guard range.start.seconds.isFinite, range.end.seconds.isFinite, range.duration.seconds > 0 else {
                    throw PreparationError.invalidInput
                }
            }

            // AVAssetWriter creates its own file. Keep the staging directory private
            // and publish only a validated result, without replacing an existing path.
            failure = .outputIO
            operation = .staging
            let directory = output.deletingLastPathComponent().appendingPathComponent(".wink-" + UUID().uuidString)
            try fm.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            defer { try? fm.removeItem(at: directory) }
            let staged = directory.appendingPathComponent("media." + suffix)
            failure = .decoding
            operation = .createReader
            let reader = try AVAssetReader(asset: asset)
            failure = .encoding
            operation = .createWriter
            let writer = try AVAssetWriter(outputURL: staged, fileType: video == nil ? .m4a : .mp4)
            operation = .configureTracks
            var tracks: [Track] = []
            if let source = videos.first, let video, let geometry {
                let track = try Track(source: source, reader: reader, writer: writer, type: .video,
                                      decode: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange],
                                      encode: geometry.settings(for: video))
                track.input.transform = geometry.transform
                tracks.append(track)
            }
            if let source = audios.first {
                tracks.append(try Track(source: source, reader: reader, writer: writer, type: .audio,
                                        decode: [AVFormatIDKey: kAudioFormatLinearPCM],
                                        encode: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: audio.rate,
                                                 AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: audio.bitRate]))
            }
            failure = .pipeline
            operation = .pipeline
            try await transcode(reader, writer, tracks: tracks, duration: duration)
            failure = .invalidOutput
            operation = .validate
            try await validate(staged, duration: duration, video: video, geometry: geometry, videoRange: videoRange,
                               audio: audio, audioRange: audioRange, operation: &operation)
            failure = .outputIO
            operation = .permissions
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: staged.path)
            try Task.checkCancellation()
            guard renamex_np(staged.path, output.path, UInt32(RENAME_EXCL)) == 0 else {
                let code = errno
                let mapped: Error = code == EEXIST ? WinkError.outputExists : PreparationError.outputIO
                throw NativeFailure(.publish, mapped, NSError(domain: NSPOSIXErrorDomain, code: Int(code)))
            }
        } catch {
            try Task.checkCancellation()
            let detail: NativeFailure
            switch error {
            case is CancellationError: throw CancellationError()
            case let reported as NativeFailure: detail = reported
            case is WinkError, is CodecError, is PreparationError:
                detail = NativeFailure(operation, error, nil)
            default: detail = NativeFailure(operation, failure, error)
            }
            diagnostics?(detail.operation, detail.mapped, detail.cause as NSError?)
            throw detail.mapped
        }
    }

    /// The video encoder uses 4:2:0 samples. AVFoundation can silently round odd
    /// dimensions down. Check both the coded and displayed geometry.
    private struct VideoGeometry: Equatable {
        let width: Int
        let height: Int
        let displaySize: CGSize
        let transform: CGAffineTransform
        let horizontalSpacing: Int
        let verticalSpacing: Int

        init(_ track: AVAssetTrack) async throws {
            displaySize = try await track.load(.naturalSize)
            transform = try await track.load(.preferredTransform)
            let formats = try await track.load(.formatDescriptions)
            guard let format = formats.first else { throw PreparationError.unsupportedDimensions }
            let pixels = CMVideoFormatDescriptionGetDimensions(format)
            width = Int(pixels.width)
            height = Int(pixels.height)
            let aspect = CMFormatDescriptionGetExtension(format, extensionKey: kCMFormatDescriptionExtension_PixelAspectRatio)
                as? [String: NSNumber]
            horizontalSpacing = aspect?[kCMFormatDescriptionKey_PixelAspectRatioHorizontalSpacing as String]?.intValue ?? 1
            verticalSpacing = aspect?[kCMFormatDescriptionKey_PixelAspectRatioVerticalSpacing as String]?.intValue ?? 1
            guard (2...16384).contains(width), (2...16384).contains(height),
                  width.isMultiple(of: 2), height.isMultiple(of: 2),
                  (2...16384).contains(displaySize.width), (2...16384).contains(displaySize.height),
                  displaySize.width.rounded() == displaySize.width, displaySize.height.rounded() == displaySize.height,
                  horizontalSpacing > 0, verticalSpacing > 0,
                  [transform.a, transform.b, transform.c, transform.d, transform.tx, transform.ty].allSatisfy({ $0.isFinite }),
                  transform.a * transform.d != transform.b * transform.c else {
                throw PreparationError.unsupportedDimensions
            }
            for item in formats {
                let size = CMVideoFormatDescriptionGetDimensions(item)
                let clean = CMVideoFormatDescriptionGetCleanAperture(item, originIsAtTopLeft: true)
                let display = CMVideoFormatDescriptionGetPresentationDimensions(item, usePixelAspectRatio: true,
                                                                               useCleanAperture: true)
                guard size.width == pixels.width, size.height == pixels.height,
                      clean == CGRect(x: 0, y: 0, width: width, height: height),
                      display == displaySize else { throw PreparationError.unsupportedDimensions }
            }
        }

        func settings(for profile: NativeVideoCodec) -> [String: Any] {
            var options: [String: Any] = [AVVideoAverageBitRateKey: 900_000]
            if profile == .hevc900GOP5 { options[AVVideoMaxKeyFrameIntervalDurationKey] = 5.0 }
            var settings: [String: Any] = [
                AVVideoCodecKey: profile.encoder, AVVideoWidthKey: width, AVVideoHeightKey: height,
                AVVideoCompressionPropertiesKey: options
            ]
            if horizontalSpacing != verticalSpacing {
                settings[AVVideoPixelAspectRatioKey] = [
                    AVVideoPixelAspectRatioHorizontalSpacingKey: horizontalSpacing,
                    AVVideoPixelAspectRatioVerticalSpacingKey: verticalSpacing
                ]
            }
            return settings
        }
    }

    private struct Track {
        let output: AVAssetReaderTrackOutput
        let input: AVAssetWriterInput

        init(source: AVAssetTrack, reader: AVAssetReader, writer: AVAssetWriter, type: AVMediaType,
             decode: [String: Any], encode: [String: Any]) throws {
            guard writer.canApply(outputSettings: encode, forMediaType: type) else { throw CodecError.codecUnavailable }
            output = AVAssetReaderTrackOutput(track: source, outputSettings: decode)
            output.alwaysCopiesSampleData = false
            input = AVAssetWriterInput(mediaType: type, outputSettings: encode)
            guard reader.canAdd(output), writer.canAdd(input) else { throw PreparationError.unsupportedTracks }
            reader.add(output)
            writer.add(input)
        }
    }

    private static func transcode(_ reader: AVAssetReader, _ writer: AVAssetWriter, tracks: [Track], duration: CMTime) async throws {
        defer {
            if reader.status == .reading { reader.cancelReading() }
            if writer.status == .writing { writer.cancelWriting() }
        }
        try Task.checkCancellation()
        guard writer.startWriting() else { throw NativeFailure(.startWriting, PreparationError.encoding, writer.error) }
        guard reader.startReading() else { throw NativeFailure(.startReading, PreparationError.decoding, reader.error) }
        writer.startSession(atSourceTime: .zero)
        var pending = Set(tracks.indices)
        var received = Set<Int>()
        var lastProgress = ContinuousClock.now
        let start = ContinuousClock.now
        while !pending.isEmpty {
            try Task.checkCancellation()
            guard start.duration(to: .now) < .seconds(300) else { throw NativeFailure(.deadline, PreparationError.pipeline, writer.error) }
            guard writer.status == .writing else { throw NativeFailure(.writerStatus, PreparationError.encoding, writer.error) }
            guard reader.status != .failed, reader.status != .cancelled else { throw NativeFailure(.readerStatus, PreparationError.decoding, reader.error) }
            var progress = false
            for index in tracks.indices where pending.contains(index) {
                let track = tracks[index]
                guard track.input.isReadyForMoreMediaData else { continue }
                if let sample = track.output.copyNextSampleBuffer() {
                    guard track.input.append(sample) else { throw NativeFailure(.append, PreparationError.encoding, writer.error) }
                    received.insert(index)
                } else {
                    guard reader.status != .failed, received.contains(index) else {
                        throw NativeFailure(.readSample, PreparationError.decoding, reader.error)
                    }
                    track.input.markAsFinished()
                    pending.remove(index)
                }
                progress = true
            }
            if progress {
                lastProgress = .now
            } else {
                guard lastProgress.duration(to: .now) < .seconds(60) else { throw NativeFailure(.noProgress, PreparationError.pipeline, writer.error) }
                try await Task.sleep(for: .milliseconds(5))
            }
        }
        guard reader.status == .completed else { throw NativeFailure(.finishReading, PreparationError.decoding, reader.error) }
        writer.endSession(atSourceTime: duration)
        writer.finishWriting(completionHandler: {})
        let finishStart = ContinuousClock.now
        while writer.status == .writing {
            try Task.checkCancellation()
            guard finishStart.duration(to: .now) < .seconds(60) else { throw NativeFailure(.finishDeadline, PreparationError.pipeline, writer.error) }
            try await Task.sleep(for: .milliseconds(10))
        }
        guard writer.status == .completed else { throw NativeFailure(.finishWriting, PreparationError.encoding, writer.error) }
    }

    // A long video can hide a truncated audio track or vice versa. Check the
    // individual presentation ranges as well as the overall movie duration.
    private static func matches(_ actual: CMTimeRange, _ source: CMTimeRange) -> Bool {
        let tolerance = min(0.1, max(0.001, source.duration.seconds * 0.02))
        return actual.duration.seconds > 0 &&
            abs(actual.start.seconds - source.start.seconds) <= tolerance &&
            abs(actual.end.seconds - source.end.seconds) <= tolerance &&
            abs(actual.duration.seconds - source.duration.seconds) <= tolerance
    }

    private static func validate(_ url: URL, duration: CMTime, video: NativeVideoCodec?, geometry: VideoGeometry?, videoRange: CMTimeRange?,
                                 audio: NativeAudioCodec, audioRange: CMTimeRange?, operation: inout RecordingOperation) async throws {
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        operation = .validateDuration
        let actual = try await asset.load(.duration)
        operation = .validateTracks
        let videos = try await asset.loadTracks(withMediaType: .video)
        let audios = try await asset.loadTracks(withMediaType: .audio)
        // A standalone M4A can report the encoded AAC extent, including
        // encoder priming and the final padded frame. Check playable samples
        // before discounting that excess. Keep movie and start checks intact.
        var presentationDuration = actual
        var playable: CMTime?
        if videoRange == nil, audioRange != nil, actual.seconds > duration.seconds {
            operation = .validateSamples
            let sound = try AVAudioFile(forReading: url)
            let rate = CMTimeScale(audio.rate)
            let frames = CMTime(value: sound.length, timescale: rate)
            let excess = (actual.seconds - frames.seconds) * Double(rate)
            let paddingLimit = 2112.0 + 1024.0 // AAC priming plus one frame
            if sound.fileFormat.sampleRate == Double(rate), (0...paddingLimit).contains(excess) {
                presentationDuration = frames
                playable = frames
            }
        }
        operation = .validateTimeline
        guard (try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) > 0,
              matches(CMTimeRange(start: .zero, duration: presentationDuration), CMTimeRange(start: .zero, duration: duration)),
              videos.count == (videoRange == nil ? 0 : 1), audios.count == (audioRange == nil ? 0 : 1) else {
            throw PreparationError.invalidOutput
        }
        if let track = videos.first, let videoRange {
            operation = .validateGeometry
            let layout: VideoGeometry
            do { layout = try await VideoGeometry(track) }
            catch is CancellationError { throw CancellationError() }
            catch { throw NativeFailure(.validateGeometry, PreparationError.invalidOutput, error) }
            operation = .validateVideo
            let formats = try await track.load(.formatDescriptions)
            guard let video, layout == geometry, matches(try await track.load(.timeRange), videoRange),
                  !formats.isEmpty, formats.allSatisfy({ CMFormatDescriptionGetMediaSubType($0) == video.subtype })
            else { throw PreparationError.invalidOutput }
        }
        if let track = audios.first, let audioRange {
            operation = .validateAudio
            let formats = try await track.load(.formatDescriptions)
            var trackRange = try await track.load(.timeRange)
            if let playable, CMTimeCompare(trackRange.duration, actual) == 0 {
                trackRange.duration = playable
            }
            guard matches(trackRange, audioRange), !formats.isEmpty else {
                throw PreparationError.invalidOutput
            }
            for format in formats {
                guard let description = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee,
                      description.mFormatID == kAudioFormatMPEG4AAC,
                      description.mSampleRate == Double(audio.rate), description.mChannelsPerFrame == 1 else {
                    throw PreparationError.invalidOutput
                }
            }
        }
    }
}
#endif
