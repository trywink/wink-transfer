#if canImport(AVFoundation) && canImport(ImageIO) && (os(macOS) || os(iOS))
import Foundation
import ImageIO
import UniformTypeIdentifiers
import WinkTransferBridge

/// Explicit recording or image conversion before creating a WNKT packet.
public enum LossyCodec: Sendable {
    case jpeg(quality: Double)
    case aac32
    case hevc900
    case h264900
}

public enum ImagePreparationError: Error, Equatable {
    case invalidQuality, unsupportedImage, unsupportedDimensions, encodingFailed
}

@available(macOS 13, iOS 16, *)
public typealias PreparationError = WinkTransferBridge.WinkTransfer.PreparationError

@available(macOS 13, iOS 16, *)
extension WinkTransfer {
    /// Restoration returns the converted file. Keep the original separately.
    public static func compressLossy(_ media: Media, to file: URL,
                                     codec: LossyCodec, receiver: Receiver = .all) async throws -> TransferPacket {
        try Task.checkCancellation()
        let fm = FileManager.default
        let staging = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: staging, withIntermediateDirectories: false,
                               attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: staging) }

        let converted: Media
        switch (media, codec) {
        case let (.jpeg(url), .jpeg(quality)), let (.heic(url), .jpeg(quality)), let (.webp(url), .jpeg(quality)):
            let output = staging.appendingPathComponent("image.jpg")
            try encodeJPEG(url, to: output, quality: quality)
            converted = .jpeg(output)
        case let (.wav(url), .aac32):
            let output = staging.appendingPathComponent("audio.m4a")
            try await WinkTransferBridge.WinkTransfer.compress(native: .audio(url, codec: .aac32), to: output)
            converted = .audio(output)
        case let (.mov(url), .hevc900), let (.mov(url), .h264900):
            let profile: Bridge.NativeVideoCodec = if case .h264900 = codec { .h264900 } else { .hevc900 }
            let output = staging.appendingPathComponent("movie.mp4")
            try await WinkTransferBridge.WinkTransfer.compress(
                native: .video(url, codec: profile, audio: .aac32), to: output)
            converted = .video(output)
        default: throw CodecError.codecUnavailable
        }
        try Task.checkCancellation()
        return try compress(converted, to: file, receiver: receiver)
    }
}

@available(macOS 13, iOS 16, *)
private extension WinkTransfer {
    static func encodeJPEG(_ url: URL, to output: URL, quality: Double) throws {
        guard (0...1).contains(quality) else { throw ImagePreparationError.invalidQuality }
        guard url.isFileURL, (url.host ?? "").isEmpty,
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let type = CGImageSourceGetType(source),
              [UTType.jpeg, .heic, .webP].contains(where: { $0.identifier == type as String }),
              CGImageSourceGetCount(source) == 1,
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else { throw ImagePreparationError.unsupportedImage }
        guard let width = info[kCGImagePropertyPixelWidth] as? Int,
              let height = info[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0, width <= 32_000_000 / height
        else { throw ImagePreparationError.unsupportedDimensions }
        guard let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              [.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo)
        else { throw ImagePreparationError.unsupportedImage }
        guard let destination = CGImageDestinationCreateWithURL(output as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw ImagePreparationError.encodingFailed }
        let options: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: quality,
            kCGImagePropertyOrientation: info[kCGImagePropertyOrientation] as? Int ?? 1
        ]
        CGImageDestinationAddImage(destination, image, options as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw ImagePreparationError.encodingFailed }
    }
}
#endif
