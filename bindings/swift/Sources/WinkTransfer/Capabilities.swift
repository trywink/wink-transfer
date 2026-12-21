#if canImport(AVFoundation) && canImport(ImageIO) && (os(macOS) || os(iOS))
import AVFoundation
import ImageIO
import UniformTypeIdentifiers
import VideoToolbox

/// Native encoders available for the reference profiles on this device.
public struct ConversionCapabilities: Sendable, Equatable {
    public let jpeg: Bool
    public let aac: Bool
    public let h264: Bool
    public let hevc: Bool
}

@available(macOS 13, iOS 16, *)
extension WinkTransfer {
    /// Probe off the UI thread. Input decoding and track layout are checked during conversion.
    public static func capabilities() -> ConversionCapabilities {
        let formats = CGImageDestinationCopyTypeIdentifiers() as? [String] ?? []
        return ConversionCapabilities(
            jpeg: formats.contains(UTType.jpeg.identifier),
            aac: canEncodeAAC(),
            h264: canEncodeVideo(kCMVideoCodecType_H264),
            hevc: canEncodeVideo(kCMVideoCodecType_HEVC)
        )
    }
}

@available(macOS 13, iOS 16, *)
private extension WinkTransfer {
    static func canEncodeAAC() -> Bool {
        guard let input = AVAudioFormat(standardFormatWithSampleRate: 24_000, channels: 1),
              let output = AVAudioFormat(settings: [
                  AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 24_000,
                  AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 32_000
              ]),
              let converter = AVAudioConverter(from: input, to: output) else { return false }
        return converter.applicableEncodeBitRates?.contains(32_000) == true
    }

    static func canEncodeVideo(_ codec: CMVideoCodecType) -> Bool {
        var encoder: VTCompressionSession?
        let status = VTCompressionSessionCreate(
            allocator: nil, width: 640, height: 360, codecType: codec,
            encoderSpecification: nil, imageBufferAttributes: nil,
            compressedDataAllocator: nil, outputCallback: nil, refcon: nil,
            compressionSessionOut: &encoder
        )
        guard status == noErr, let encoder else { return false }
        defer { VTCompressionSessionInvalidate(encoder) }
        guard VTSessionSetProperty(encoder, key: kVTCompressionPropertyKey_AverageBitRate,
                                   value: 900_000 as CFNumber) == noErr else { return false }
        return VTCompressionSessionPrepareToEncodeFrames(encoder) == noErr
    }
}
#endif
