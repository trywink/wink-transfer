import Foundation
import WinkTransferBridge

public enum WinkTransfer {
    public static func packetSize(for media: Media, codec: Codec = .default,
                                  receiver: Receiver = .all) throws -> Int64 {
        try Bridge.packetSize(for: media.request(codec), receiver: receiver)
    }

    public static func compress(_ media: Media, to file: URL, codec: Codec = .default,
                                receiver: Receiver = .all) throws -> TransferPacket {
        try Bridge.compress(media.request(codec), to: file, receiver: receiver)
        return TransferPacket(file: file)
    }

    public static func restore(_ packet: TransferPacket, to directory: URL) throws -> Media {
        try Media(restored: Bridge.restoreFile(packet.file, to: directory))
    }
}
