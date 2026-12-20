import Foundation
import CWinkTransfer

/// Swift bridge for the native file ABI.
public enum WinkTransfer {
    static func checkVersion() throws {
        if wt_version() != 1 { throw WinkError.abiVersion }
    }

    static func check(_ code: Int32) throws {
        switch code {
        case 0: return
        case 1: throw WinkError.invalidInput
        case 2: throw WinkError.limitExceeded
        case 3: throw WinkError.unsupported
        case 4: throw WinkError.invalidBuffer
        case 5: throw WinkError.internalFailure
        case 6: throw WinkError.io
        case 7: throw WinkError.outputExists
        case 8: throw CodecError.codecUnavailable
        case 9: throw CodecError.noGain
        default: throw WinkError.internalFailure
        }
    }

    static func pathBytes(_ url: URL) throws -> [UInt8] {
        guard url.isFileURL, url.host == nil || url.host == "" || url.host == "localhost" else {
            throw WinkError.invalidPath
        }
        let path = url.path
        guard path.hasPrefix("/"), !path.utf8.contains(0) else { throw WinkError.invalidPath }
        return Array(path.utf8)
    }

    private static func compress(kind: UInt32, input: URL, audio: URL?, output: URL,
                                 codec: UInt32, receiver: Receiver) throws {
        try checkVersion()
        let source = try pathBytes(input), destination = try pathBytes(output)
        let sound = try audio.map(pathBytes) ?? []
        let code = source.withUnsafeBufferPointer { main in
            destination.withUnsafeBufferPointer { target in
                sound.withUnsafeBufferPointer { bytes in
                    wt_compress_file_with_codec(kind, codec, receiver.mask, main.baseAddress, main.count,
                                                bytes.isEmpty ? nil : bytes.baseAddress, bytes.count,
                                                target.baseAddress, target.count)
                }
            }
        }
        try check(code)
    }

    private static func decompress(_ input: URL, to outputDirectory: URL) throws -> UInt32 {
        try checkVersion()
        let source = try pathBytes(input), destination = try pathBytes(outputDirectory)
        var kind: UInt32 = 0
        let code = source.withUnsafeBufferPointer { main in
            destination.withUnsafeBufferPointer { target in
                wt_decompress_file(main.baseAddress, main.count, target.baseAddress, target.count, &kind)
            }
        }
        try check(code)
        return kind
    }

    /// Exact packet length before sealing, without writing a packet.
    static func packetSize(for media: Media<URL>) throws -> Int64 {
        try packetSize(for: media, receiver: .all)
    }

    static func packetSize(for media: Media<URL>, receiver: Receiver) throws -> Int64 {
        try packetSize(for: Selection(media: media, codec: WT_CODEC_AUTO), receiver: receiver)
    }

    package static func packetSize(for selection: Selection<URL>, receiver: Receiver = .all) throws -> Int64 {
        try checkVersion()
        let p = selection.media.parts
        let source = try pathBytes(p.main)
        let sound = try p.audio.map(pathBytes) ?? []
        var length = 0
        let code = source.withUnsafeBufferPointer { main in
            sound.withUnsafeBufferPointer { audio in
                wt_packet_size_with_codec(p.kind, selection.codec, receiver.mask, main.baseAddress, main.count,
                                          audio.isEmpty ? nil : audio.baseAddress, audio.count, &length)
            }
        }
        try check(code)
        return Int64(length)
    }

    static func compress(_ media: Media<URL>, to packet: URL) throws {
        try compress(media, to: packet, receiver: .all)
    }

    static func compress(_ media: Media<URL>, to packet: URL, receiver: Receiver) throws {
        try compress(Selection(media: media, codec: WT_CODEC_AUTO), to: packet, receiver: receiver)
    }

    package static func compress(_ selection: Selection<URL>, to packet: URL, receiver: Receiver = .all) throws {
        let p = selection.media.parts
        try compress(kind: p.kind, input: p.main, audio: p.audio, output: packet,
                     codec: selection.codec, receiver: receiver)
    }

    package static func restoreFile(_ input: URL, to directory: URL) throws -> Media<URL> {
        let kind = try decompress(input, to: directory)
        let main = directory.appendingPathComponent("main")
        switch kind {
        case 0: return .raw(main)
        case 1: return .png(main)
        case 2: return .audio(main)
        case 3:
            let audio = directory.appendingPathComponent("audio")
            return .video(main, audio: FileManager.default.fileExists(atPath: audio.path) ? audio : nil)
        case 4: return .jpeg(main)
        case 5: return .heic(main)
        case 6: return .webp(main)
        case 7: return .wav(main)
        case 8: return .mov(main)
        default: throw WinkError.unsupported
        }
    }
}

extension WinkTransfer {
    /// Prepared media. Only a video can carry a separate audio track.
    package enum Media<Source> {
        case raw(Source)
        case png(Source)
        case audio(Source)
        case video(Source, audio: Source? = nil)
        case jpeg(Source)
        case heic(Source)
        case webp(Source)
        case wav(Source)
        case mov(Source)

        var parts: (kind: UInt32, main: Source, audio: Source?) {
            switch self {
            case .raw(let main): return (0, main, nil)
            case .png(let main): return (1, main, nil)
            case .audio(let main): return (2, main, nil)
            case .video(let main, let audio): return (3, main, audio)
            case .jpeg(let main): return (4, main, nil)
            case .heic(let main): return (5, main, nil)
            case .webp(let main): return (6, main, nil)
            case .wav(let main): return (7, main, nil)
            case .mov(let main): return (8, main, nil)
            }
        }
    }

    /// A one-call WNKT compression request. Restoring a packet still returns Media.
    package struct Selection<Source> {
        let media: Media<Source>
        let codec: UInt32

        package func applying(_ choice: Codec) throws -> Self {
            let value: UInt32
            switch (media, choice) {
            case (_, .default): value = WT_CODEC_AUTO
            case (_, .uncompressed): value = WT_CODEC_ORIGINAL
            case (.png, .webPLossless): value = WT_CODEC_WEBP_LOSSLESS
            case (.png, .deltaBrotli6): value = WT_CODEC_DELTA_BROTLI6
            case (.audio, .brotli9), (.video(_, .some), .brotli9),
                 (.jpeg, .brotli9), (.heic, .brotli9), (.webp, .brotli9),
                 (.wav, .brotli9), (.mov, .brotli9):
                value = WT_CODEC_BROTLI9
            default: throw CodecError.codecUnavailable
            }
            return Self(media: media, codec: value)
        }

        package static func jpeg(_ input: Source) -> Self {
            Self(media: .jpeg(input), codec: WT_CODEC_AUTO)
        }

        package static func heic(_ input: Source) -> Self {
            Self(media: .heic(input), codec: WT_CODEC_AUTO)
        }

        package static func webp(_ input: Source) -> Self {
            Self(media: .webp(input), codec: WT_CODEC_AUTO)
        }

        package static func wav(_ input: Source) -> Self {
            Self(media: .wav(input), codec: WT_CODEC_AUTO)
        }

        package static func mov(_ input: Source) -> Self {
            Self(media: .mov(input), codec: WT_CODEC_AUTO)
        }

        package static func raw(_ input: Source, codec: RawCodec) -> Self {
            Self(media: .raw(input), codec: codec.value)
        }

        package static func png(_ input: Source, codec: PNGCodec) -> Self {
            Self(media: .png(input), codec: codec.value)
        }

        package static func audio(_ input: Source, codec: AudioCodec) -> Self {
            Self(media: .audio(input), codec: codec.value)
        }

        /// A video without separate audio is always carried unchanged.
        package static func video(_ input: Source, codec: RawCodec) -> Self {
            Self(media: .video(input), codec: codec.value)
        }

        /// The codec applies only to the separate audio track.
        package static func video(_ input: Source, audio: Source, codec: AudioCodec) -> Self {
            Self(media: .video(input, audio: audio), codec: codec.value)
        }
    }
}

extension WinkTransfer.Media: Sendable where Source: Sendable {}
extension WinkTransfer.Selection: Sendable where Source: Sendable {}
