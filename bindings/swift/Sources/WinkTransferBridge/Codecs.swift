import CWinkTransfer

public enum WinkError: Error, Equatable {
    case abiVersion, invalidBuffer, invalidPath, invalidInput
    case limitExceeded, unsupported, internalFailure, io, outputExists
}

extension WinkTransfer {
    public enum CodecError: Error, Equatable {
        case codecUnavailable, noGain
    }

    public enum Codec: Sendable, Equatable {
        case `default`, uncompressed, webPLossless, deltaBrotli6, brotli9
    }

    public enum RawCodec: Sendable, Equatable {
        case `default`, uncompressed
    }

    public enum PNGCodec: Sendable, Equatable {
        case `default`, uncompressed, webPLossless, deltaBrotli6
    }

    public enum AudioCodec: Sendable, Equatable {
        case `default`, uncompressed, brotli9
    }

    /// The codecs a recipient accepts. An empty set allows none.
    public struct Receiver: ExpressibleByArrayLiteral, Sendable, Equatable {
        public enum Format: CaseIterable, Sendable {
            case uncompressed, webPLossless, deltaBrotli6, brotli9
        }

        public let formats: Set<Format>
        public init(formats: Set<Format>) { self.formats = formats }
        public init(arrayLiteral formats: Format...) { self.init(formats: Set(formats)) }

        public static let uncompressed: Self = [.uncompressed]
        public static let webPLossless: Self = [.webPLossless]
        public static let deltaBrotli6: Self = [.deltaBrotli6]
        public static let brotli9: Self = [.brotli9]
        public static let all = Self(formats: Set(Format.allCases))
    }
}

// Only the native adapter needs the C constants.
extension WinkTransfer.Receiver {
    var mask: UInt32 {
        formats.reduce(into: 0) { bits, format in
            switch format {
            case .uncompressed: bits |= WT_SUPPORT_ORIGINAL
            case .webPLossless: bits |= WT_SUPPORT_WEBP_LOSSLESS
            case .deltaBrotli6: bits |= WT_SUPPORT_DELTA_BROTLI6
            case .brotli9: bits |= WT_SUPPORT_BROTLI9
            }
        }
    }
}

extension WinkTransfer.RawCodec {
    var value: UInt32 {
        switch self {
        case .default: return WT_CODEC_AUTO
        case .uncompressed: return WT_CODEC_ORIGINAL
        }
    }
}

extension WinkTransfer.PNGCodec {
    var value: UInt32 {
        switch self {
        case .default: return WT_CODEC_AUTO
        case .uncompressed: return WT_CODEC_ORIGINAL
        case .webPLossless: return WT_CODEC_WEBP_LOSSLESS
        case .deltaBrotli6: return WT_CODEC_DELTA_BROTLI6
        }
    }
}

extension WinkTransfer.AudioCodec {
    var value: UInt32 {
        switch self {
        case .default: return WT_CODEC_AUTO
        case .uncompressed: return WT_CODEC_ORIGINAL
        case .brotli9: return WT_CODEC_BROTLI9
        }
    }
}
