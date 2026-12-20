import Foundation
import WinkTransferBridge

typealias Bridge = WinkTransferBridge.WinkTransfer
public typealias Receiver = WinkTransferBridge.WinkTransfer.Receiver
public typealias Codec = WinkTransferBridge.WinkTransfer.Codec
public typealias CodecError = WinkTransferBridge.WinkTransfer.CodecError
public typealias WinkError = WinkTransferBridge.WinkError

/// A WNKT file. Received files are validated when restored.
public struct TransferPacket: Sendable, Equatable {
    public let file: URL
    public init(file: URL) { self.file = file }
}

/// The local file or files for a single transfer.
public enum Media: Sendable {
    case raw(URL)
    case png(URL)
    case audio(URL)
    case video(URL)
    case videoWithAudio(URL, audio: URL)
    case jpeg(URL)
    case heic(URL)
    case webp(URL)
    case wav(URL)
    case mov(URL)
}

extension Media {
    func request(_ codec: Codec) throws -> Bridge.Selection<URL> {
        let source: Bridge.Media<URL>
        switch self {
        case let .raw(url): source = .raw(url)
        case let .png(url): source = .png(url)
        case let .audio(url): source = .audio(url)
        case let .video(url): source = .video(url)
        case let .videoWithAudio(url, audio): source = .video(url, audio: audio)
        case let .jpeg(url): source = .jpeg(url)
        case let .heic(url): source = .heic(url)
        case let .webp(url): source = .webp(url)
        case let .wav(url): source = .wav(url)
        case let .mov(url): source = .mov(url)
        }
        return try Bridge.Selection.make(source, codec: codec)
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
