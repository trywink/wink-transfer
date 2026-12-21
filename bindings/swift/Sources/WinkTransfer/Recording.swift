#if canImport(AVFoundation) && (os(macOS) || os(iOS))
import Foundation
import OSLog
import WinkTransferBridge

public typealias RecordingOperation = WinkTransferBridge.RecordingOperation

/// Explicit lossy conversions for voice notes and screen recordings.
public enum RecordingConversion: Sendable {
    /// One audio track to mono AAC at 16 kbit/s in M4A.
    case aac16(URL)
    /// One video track to HEVC at 900 kbit/s, plus mono AAC if audio is present.
    case hevc900AAC16(URL)
    /// One video track to H.264 at 900 kbit/s, plus mono AAC if audio is present.
    case h264900AAC16(URL)
}

/// Path-free diagnostics for errors thrown by `WinkTransfer.transcode(_:to:)`.
@available(macOS 13, iOS 16, *)
public enum RecordingFailureStage: Equatable, Sendable {
    case input, tracks, dimensions, decoding, encoding, pipeline
    case validation, output, unavailable, cancelled, unknown

    public static func classify(_ error: Error) -> Self {
        switch error {
        case let diagnostic as RecordingDiagnostic: return diagnostic.stage
        case is CancellationError: return .cancelled
        case PreparationError.invalidInput, WinkError.invalidInput, WinkError.invalidPath: return .input
        case PreparationError.unsupportedTracks: return .tracks
        case PreparationError.unsupportedDimensions: return .dimensions
        case PreparationError.decoding: return .decoding
        case PreparationError.encoding: return .encoding
        case PreparationError.pipeline: return .pipeline
        case PreparationError.invalidOutput: return .validation
        case PreparationError.outputIO, WinkError.outputExists, WinkError.io: return .output
        case CodecError.codecUnavailable, WinkError.unsupported: return .unavailable
        default: return .unknown
        }
    }
}

/// The original system cause may include private URLs. Do not log it directly.
@available(macOS 13, iOS 16, *)
public struct RecordingDiagnostic: Error, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    public let stage: RecordingFailureStage
    public let operation: RecordingOperation
    public let cause: NSError?

    public var description: String { "RecordingDiagnostic(\(stage), \(operation))" }
    public var debugDescription: String { description }

    private static let logger = Logger(subsystem: "dev.trywink.transfer", category: "Recording")
    private static let domains = [
        NSCocoaErrorDomain, NSOSStatusErrorDomain, NSPOSIXErrorDomain,
        "AVFoundationErrorDomain", "CoreMediaErrorDomain", "NSURLErrorDomain"
    ]

    fileprivate func log(codec: String) {
        var current = cause
        for depth in 0...2 {
            let domain = Self.domains.first { $0 == current?.domain } ?? (current == nil ? "none" : "other")
            let code = current?.code ?? 0
            Self.logger.error("codec=\(codec, privacy: .public) operation=\(String(describing: operation), privacy: .public) depth=\(depth) domain=\(domain, privacy: .public) code=\(code)")
            guard let next = current?.userInfo[NSUnderlyingErrorKey] as? NSError else { break }
            current = next
        }
    }
}

@available(macOS 13, iOS 16, *)
extension WinkTransfer {
    /// Write a new playable recording without creating a WNKT packet.
    @discardableResult
    public static func transcode(_ conversion: RecordingConversion, to output: URL) async throws -> Media {
        try await transcode(conversion, to: output, diagnostics: { _ in })
    }

    /// Reports one diagnostic on failure. Cancellation skips the callback.
    @discardableResult
    public static func transcode(_ conversion: RecordingConversion, to output: URL,
                                 diagnostics: @escaping @Sendable (RecordingDiagnostic) -> Void) async throws -> Media {
        let request: Bridge.NativeMedia
        let codec: String
        let result: Media
        switch conversion {
        case let .aac16(input):
            request = .audio(input, codec: .aac16)
            codec = "aac16"
            result = .audio(output)
        case let .h264900AAC16(input):
            request = .video(input, codec: .h264900, audio: .aac16)
            codec = "h264900AAC16"
            result = .video(output)
        case let .hevc900AAC16(input):
            request = .video(input, codec: .hevc900, audio: .aac16)
            codec = "hevc900AAC16"
            result = .video(output)
        }
        try await Bridge.compress(native: request, to: output) { operation, error, cause in
            let stage: RecordingFailureStage
            switch operation {
            case .outputPath: stage = .output
            case .inputGeometry: stage = .dimensions
            case .inputVideoTracks, .inputAudioTracks: stage = .tracks
            default: stage = .classify(error)
            }
            let diagnostic = RecordingDiagnostic(stage: stage, operation: operation, cause: cause)
            diagnostic.log(codec: codec)
            diagnostics(diagnostic)
        }
        return result
    }
}
#endif
