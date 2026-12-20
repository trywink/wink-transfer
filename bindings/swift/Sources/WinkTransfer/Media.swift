import Foundation
import WinkTransferBridge

typealias Bridge = WinkTransferBridge.WinkTransfer
public typealias PNGCodec = WinkTransferBridge.WinkTransfer.PNGCodec
public typealias AudioCodec = WinkTransferBridge.WinkTransfer.AudioCodec
public typealias RawCodec = WinkTransferBridge.WinkTransfer.RawCodec
public typealias Receiver = WinkTransferBridge.WinkTransfer.Receiver
public typealias Codec = WinkTransferBridge.WinkTransfer.Codec
public typealias CodecError = WinkTransferBridge.WinkTransfer.CodecError
public typealias WinkError = WinkTransferBridge.WinkError

/// A WNKT file. Received files are validated when restored.
public struct TransferPacket: Sendable, Equatable {
    public let file: URL
    public init(file: URL) { self.file = file }
}

/// Local files. The codec specifies how to encode them on the next transfer.
public enum Media: Sendable {
    case raw(URL, codec: RawCodec = .default)
    case png(URL, codec: PNGCodec = .default)
    case audio(URL, codec: AudioCodec = .default)
    case video(URL, codec: RawCodec = .default)
    case videoWithAudio(URL, audio: URL, codec: AudioCodec = .default)
    case jpeg(URL)
    case heic(URL)
    case webp(URL)
    case wav(URL)
    case mov(URL)
}

extension Media {
    func request(_ codec: Codec?) throws -> Bridge.Selection<URL> {
        guard let codec else { return selection }
        return try selection.applying(codec)
    }

    private var selection: Bridge.Selection<URL> {
        switch self {
        case let .raw(url, codec): return .raw(url, codec: codec)
        case let .png(url, codec): return .png(url, codec: codec)
        case let .audio(url, codec): return .audio(url, codec: codec)
        case let .video(url, codec): return .video(url, codec: codec)
        case let .videoWithAudio(url, audio, codec): return .video(url, audio: audio, codec: codec)
        case let .jpeg(url): return .jpeg(url)
        case let .heic(url): return .heic(url)
        case let .webp(url): return .webp(url)
        case let .wav(url): return .wav(url)
        case let .mov(url): return .mov(url)
        }
    }

    init(restored: Bridge.Media<URL>) {
        switch restored {
        case let .raw(url): self = .raw(url)
        case let .png(url): self = .png(url)
        case let .audio(url): self = .audio(url)
        case let .video(url, .some(audio)): self = .videoWithAudio(url, audio: audio)
        case let .video(url, nil): self = .video(url)
        case let .jpeg(url): self = .jpeg(url)
        case let .heic(url): self = .heic(url)
        case let .webp(url): self = .webp(url)
        case let .wav(url): self = .wav(url)
        case let .mov(url): self = .mov(url)
        }
    }
}
