#if canImport(AVFoundation) && (os(macOS) || os(iOS))
import Foundation
import WinkTransferBridge

/// Explicit lossy conversions for voice notes and screen recordings.
public enum RecordingConversion: Sendable {
    /// One audio track to mono AAC at 16 kbit/s in M4A.
    case aac16(URL)
    /// One video track to HEVC at 900 kbit/s, plus mono AAC if audio is present.
    case hevc900AAC16(URL)
}

@available(macOS 13, iOS 16, *)
extension WinkTransfer {
    /// Write a new playable recording without creating a WNKT packet.
    @discardableResult
    public static func transcode(_ conversion: RecordingConversion, to output: URL) async throws -> Media {
        switch conversion {
        case let .aac16(input):
            try await Bridge.compress(native: .audio(input, codec: .aac16), to: output)
            return .audio(output)
        case let .hevc900AAC16(input):
            try await Bridge.compress(native: .video(input, codec: .hevc900, audio: .aac16), to: output)
            return .video(output)
        }
    }
}
#endif
