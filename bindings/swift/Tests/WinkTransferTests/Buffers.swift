import Foundation
import CWinkTransfer
@testable import WinkTransferBridge

// Internal memory operations used by the ABI regression tests.
extension WinkTransfer {
    /// Transfer native ownership before Foundation can invoke the deallocator,
    /// including its immediate invocation when small Data values are inlined.
    private static func take(_ buffer: inout WtBuffer) throws -> Data {
        if buffer.len == 0 {
            wt_free(&buffer)
            return Data()
        }
        guard let pointer = buffer.data else { throw WinkError.invalidBuffer }
        let count = buffer.len
        let address = UInt(bitPattern: pointer)
        buffer = WtBuffer(data: nil, len: 0)
        return Data(bytesNoCopy: UnsafeMutableRawPointer(pointer), count: count,
                    deallocator: .custom { _, _ in
            var owned = WtBuffer(data: UnsafeMutablePointer<UInt8>(bitPattern: address), len: count)
            wt_free(&owned)
        })
    }

    static func compress(kind: UInt32, input: Data, audio: Data = Data()) throws -> Data {
        try compress(kind: kind, input: input, audio: audio, codec: WT_CODEC_AUTO, receiver: .all)
    }

    private static func compress(kind: UInt32, input: Data, audio: Data,
                                 codec: UInt32, receiver: Receiver) throws -> Data {
        try input.withUnsafeBytes { main in
            try audio.withUnsafeBytes { sound in
                try compress(kind: kind, borrowed: main, audio: sound, codec: codec, receiver: receiver)
            }
        }
    }

    /// Input pointers are borrowed synchronously and never retained.
    static func compress(kind: UInt32, borrowed: UnsafeRawBufferPointer,
                                audio: UnsafeRawBufferPointer? = nil) throws -> Data {
        try compress(kind: kind, borrowed: borrowed, audio: audio, codec: WT_CODEC_AUTO, receiver: .all)
    }

    private static func compress(kind: UInt32, borrowed: UnsafeRawBufferPointer,
                                 audio: UnsafeRawBufferPointer?, codec: UInt32, receiver: Receiver) throws -> Data {
        try checkVersion()
        var output = WtBuffer(data: nil, len: 0)
        defer { wt_free(&output) }
        try check(wt_pack_with_codec(kind, codec, receiver.mask,
                                     borrowed.bindMemory(to: UInt8.self).baseAddress, borrowed.count,
                                     audio?.bindMemory(to: UInt8.self).baseAddress, audio?.count ?? 0, &output))
        return try take(&output)
    }

    static func decompress(_ packet: Data) throws -> (kind: UInt32, main: Data, audio: Data) {
        try unpack(packet)
    }

    static func pack(kind: UInt32, input: Data, audio: Data = Data()) throws -> Data {
        try compress(kind: kind, input: input, audio: audio)
    }

    static func unpack(_ packet: Data) throws -> (kind: UInt32, main: Data, audio: Data) {
        try checkVersion()
        var kind: UInt32 = 0
        var main = WtBuffer(data: nil, len: 0), audio = WtBuffer(data: nil, len: 0)
        defer { wt_free(&main); wt_free(&audio) }
        let code = packet.withUnsafeBytes { bytes in
            wt_unpack(bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count, &kind, &main, &audio)
        }
        try check(code)
        return (kind, try take(&main), try take(&audio))
    }

    static func compress(_ media: Media<Data>) throws -> Data {
        try compress(media, receiver: .all)
    }

    static func compress(_ media: Media<Data>, receiver: Receiver) throws -> Data {
        try compress(Selection(media: media, codec: WT_CODEC_AUTO), receiver: receiver)
    }

    static func compress(_ selection: Selection<Data>, receiver: Receiver = .all) throws -> Data {
        let p = selection.media.parts
        return try compress(kind: p.kind, input: p.main, audio: p.audio ?? Data(),
                            codec: selection.codec, receiver: receiver)
    }

    static func compress(_ media: Media<UnsafeRawBufferPointer>) throws -> Data {
        try compress(media, receiver: .all)
    }

    static func compress(_ media: Media<UnsafeRawBufferPointer>, receiver: Receiver) throws -> Data {
        try compress(Selection(media: media, codec: WT_CODEC_AUTO), receiver: receiver)
    }

    static func compress(_ selection: Selection<UnsafeRawBufferPointer>, receiver: Receiver = .all) throws -> Data {
        let p = selection.media.parts
        return try compress(kind: p.kind, borrowed: p.main, audio: p.audio, codec: selection.codec, receiver: receiver)
    }

    /// Typed alternative to the original tuple API.
    static func restore(_ packet: Data) throws -> Media<Data> {
        let decoded = try decompress(packet)
        switch decoded.kind {
        case 0: return .raw(decoded.main)
        case 1: return .png(decoded.main)
        case 2: return .audio(decoded.main)
        case 3: return .video(decoded.main, audio: decoded.audio.isEmpty ? nil : decoded.audio)
        case 4: return .jpeg(decoded.main)
        case 5: return .heic(decoded.main)
        case 6: return .webp(decoded.main)
        case 7: return .wav(decoded.main)
        case 8: return .mov(decoded.main)
        default: throw WinkError.invalidBuffer
        }
    }
}

// Per-format fixtures for the memory ABI tests.
extension WinkTransfer {
    enum RawCodec: Sendable, Equatable {
        case `default`, uncompressed
    }

    enum PNGCodec: Sendable, Equatable {
        case `default`, uncompressed, webPLossless, deltaBrotli6
    }

    enum AudioCodec: Sendable, Equatable {
        case `default`, uncompressed, brotli9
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

extension WinkTransfer.Selection {
    static func raw(_ input: Source, codec: WinkTransfer.RawCodec) -> Self {
        Self(media: .raw(input), codec: codec.value)
    }

    static func png(_ input: Source, codec: WinkTransfer.PNGCodec) -> Self {
        Self(media: .png(input), codec: codec.value)
    }

    static func audio(_ input: Source, codec: WinkTransfer.AudioCodec) -> Self {
        Self(media: .audio(input), codec: codec.value)
    }

    /// A video without separate audio is always carried unchanged.
    static func video(_ input: Source, codec: WinkTransfer.RawCodec) -> Self {
        Self(media: .video(input), codec: codec.value)
    }

    /// The codec applies only to the separate audio track.
    static func video(_ input: Source, audio: Source, codec: WinkTransfer.AudioCodec) -> Self {
        Self(media: .video(input, audio: audio), codec: codec.value)
    }
}
