import Foundation
import WinkTransferBridge

private typealias Bridge = WinkTransferBridge.WinkTransfer
public typealias PNGCodec = WinkTransferBridge.WinkTransfer.PNGCodec
public typealias AudioCodec = WinkTransferBridge.WinkTransfer.AudioCodec
public typealias RawCodec = WinkTransferBridge.WinkTransfer.RawCodec
public typealias Receiver = WinkTransferBridge.WinkTransfer.Receiver
public typealias CodecError = WinkTransferBridge.WinkTransfer.CodecError
public typealias WinkError = WinkTransferBridge.WinkError

/// A WNKT1 file. Received files are validated when restored.
public struct TransferPacket: Sendable, Equatable {
    public let file: URL
    public init(file: URL) { self.file = file }
}

/// Local files. The codec specifies how to encode them on the next transfer.
public enum Media: Sendable {
    case raw(URL, codec: RawCodec = .auto)
    case png(URL, codec: PNGCodec = .auto)
    case audio(URL, codec: AudioCodec = .auto)
    case video(URL, codec: RawCodec = .auto)
    case videoWithAudio(URL, audio: URL, codec: AudioCodec = .auto)

    fileprivate var selection: Bridge.Selection<URL> {
        switch self {
        case let .raw(url, codec): return .raw(url, codec: codec)
        case let .png(url, codec): return .png(url, codec: codec)
        case let .audio(url, codec): return .audio(url, codec: codec)
        case let .video(url, codec): return .video(url, codec: codec)
        case let .videoWithAudio(url, audio, codec): return .video(url, audio: audio, codec: codec)
        }
    }
}

public enum WinkTransfer {
    public static func packetSize(for media: Media, receiver: Receiver = .all) throws -> Int64 {
        try Bridge.packetSize(for: media.selection, receiver: receiver)
    }

    public static func compress(_ media: Media, to file: URL,
                                receiver: Receiver = .all) throws -> TransferPacket {
        try Bridge.compress(media.selection, to: file, receiver: receiver)
        return TransferPacket(file: file)
    }

    public static func restore(_ packet: TransferPacket, to directory: URL) throws -> Media {
        let kind = try Bridge.decompress(packet.file, to: directory)
        let main = directory.appendingPathComponent("main")
        switch kind {
        case 0: return .raw(main)
        case 1: return .png(main)
        case 2: return .audio(main)
        case 3:
            let audio = directory.appendingPathComponent("audio")
            return FileManager.default.fileExists(atPath: audio.path)
                ? .videoWithAudio(main, audio: audio) : .video(main)
        default: throw WinkError.invalidBuffer
        }
    }
}
