import Foundation
import CWinkTransfer

public enum WinkError: Error, Equatable { case abiVersion, native(Int32), invalidBuffer, invalidPath }

public enum WinkTransfer {
    public enum CodecError: Error, Equatable {
        /// The input, profile or receiver excludes the requested codec.
        case codecUnavailable
        /// The requested WNKT1 transform did not shrink its payload.
        case noGain
    }

    private static func checkVersion() throws {
        if wt_version() != 1 { throw WinkError.abiVersion }
    }

    private static func check(_ code: Int32) throws {
        switch code {
        case 0: return
        case 8: throw CodecError.codecUnavailable
        case 9: throw CodecError.noGain
        default: throw WinkError.native(code)
        }
    }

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

    public static func compress(kind: UInt32, input: Data, audio: Data = Data()) throws -> Data {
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
    public static func compress(kind: UInt32, borrowed: UnsafeRawBufferPointer,
                                audio: UnsafeRawBufferPointer? = nil) throws -> Data {
        try compress(kind: kind, borrowed: borrowed, audio: audio, codec: WT_CODEC_AUTO, receiver: .all)
    }

    private static func compress(kind: UInt32, borrowed: UnsafeRawBufferPointer,
                                 audio: UnsafeRawBufferPointer?, codec: UInt32, receiver: Receiver) throws -> Data {
        try checkVersion()
        var output = WtBuffer(data: nil, len: 0)
        defer { wt_free(&output) }
        try check(wt_pack_with_codec(kind, codec, receiver.rawValue,
                                     borrowed.bindMemory(to: UInt8.self).baseAddress, borrowed.count,
                                     audio?.bindMemory(to: UInt8.self).baseAddress, audio?.count ?? 0, &output))
        return try take(&output)
    }

    public static func decompress(_ packet: Data) throws -> (kind: UInt32, main: Data, audio: Data) {
        try unpack(packet)
    }

    static func pathBytes(_ url: URL) throws -> [UInt8] {
        guard url.isFileURL, url.host == nil || url.host == "" || url.host == "localhost" else {
            throw WinkError.invalidPath
        }
        let path = url.path
        guard path.hasPrefix("/"), !path.utf8.contains(0) else { throw WinkError.invalidPath }
        return Array(path.utf8)
    }

    public static func compress(kind: UInt32, input: URL, audio: URL? = nil, output: URL) throws {
        try compress(kind: kind, input: input, audio: audio, output: output, codec: WT_CODEC_AUTO, receiver: .all)
    }

    private static func compress(kind: UInt32, input: URL, audio: URL?, output: URL,
                                 codec: UInt32, receiver: Receiver) throws {
        try checkVersion()
        let source = try pathBytes(input), destination = try pathBytes(output)
        let sound = try audio.map(pathBytes) ?? []
        let code = source.withUnsafeBufferPointer { main in
            destination.withUnsafeBufferPointer { target in
                sound.withUnsafeBufferPointer { bytes in
                    wt_compress_file_with_codec(kind, codec, receiver.rawValue, main.baseAddress, main.count,
                                                bytes.isEmpty ? nil : bytes.baseAddress, bytes.count,
                                                target.baseAddress, target.count)
                }
            }
        }
        try check(code)
    }

    public static func decompress(_ input: URL, to outputDirectory: URL) throws -> UInt32 {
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

    public static func pack(kind: UInt32, input: Data, audio: Data = Data()) throws -> Data {
        try compress(kind: kind, input: input, audio: audio)
    }

    public static func unpack(_ packet: Data) throws -> (kind: UInt32, main: Data, audio: Data) {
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
}

extension WinkTransfer {
    /// Prepared media. Only a video can carry a separate audio track.
    public enum Media<Source> {
        case raw(Source)
        case png(Source)
        case audio(Source)
        case video(Source, audio: Source? = nil)
        case jpeg(Source)
        case heic(Source)
        case webp(Source)
        case wav(Source)
        case mov(Source)

        fileprivate var parts: (kind: UInt32, main: Source, audio: Source?) {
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

    /// WNKT1 transforms the recipient can decode. An empty set allows none.
    public struct Receiver: OptionSet, Sendable {
        public let rawValue: UInt32
        public init(rawValue: UInt32) { self.rawValue = rawValue }
        public static let original = Self(rawValue: WT_SUPPORT_ORIGINAL)
        public static let webPLossless = Self(rawValue: WT_SUPPORT_WEBP_LOSSLESS)
        public static let deltaBrotli6 = Self(rawValue: WT_SUPPORT_DELTA_BROTLI6)
        public static let brotli9 = Self(rawValue: WT_SUPPORT_BROTLI9)
        public static let all = Self(rawValue: WT_SUPPORT_ALL)
    }

    public struct RawCodec: Sendable, Equatable {
        fileprivate let value: UInt32
        public static let auto = Self(value: WT_CODEC_AUTO)
        public static let original = Self(value: WT_CODEC_ORIGINAL)
    }

    public struct PNGCodec: Sendable, Equatable {
        fileprivate let value: UInt32
        public static let auto = Self(value: WT_CODEC_AUTO)
        public static let original = Self(value: WT_CODEC_ORIGINAL)
        public static let webPLossless = Self(value: WT_CODEC_WEBP_LOSSLESS)
        public static let deltaBrotli6 = Self(value: WT_CODEC_DELTA_BROTLI6)
    }

    public struct AudioCodec: Sendable, Equatable {
        fileprivate let value: UInt32
        public static let auto = Self(value: WT_CODEC_AUTO)
        public static let original = Self(value: WT_CODEC_ORIGINAL)
        public static let brotli9 = Self(value: WT_CODEC_BROTLI9)
    }

    public enum Codec: Sendable, Equatable {
        case auto, original, webPLossless, deltaBrotli6, brotli9
    }

    /// A one-call WNKT1 compression request. Restoring a packet still returns Media.
    public struct Selection<Source> {
        fileprivate let media: Media<Source>
        fileprivate let codec: UInt32

        public func applying(_ choice: Codec) throws -> Self {
            let value: UInt32
            switch (media, choice) {
            case (_, .auto): value = WT_CODEC_AUTO
            case (_, .original): value = WT_CODEC_ORIGINAL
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

        public static func jpeg(_ input: Source) -> Self {
            Self(media: .jpeg(input), codec: WT_CODEC_AUTO)
        }

        public static func heic(_ input: Source) -> Self {
            Self(media: .heic(input), codec: WT_CODEC_AUTO)
        }

        public static func webp(_ input: Source) -> Self {
            Self(media: .webp(input), codec: WT_CODEC_AUTO)
        }

        public static func wav(_ input: Source) -> Self {
            Self(media: .wav(input), codec: WT_CODEC_AUTO)
        }

        public static func mov(_ input: Source) -> Self {
            Self(media: .mov(input), codec: WT_CODEC_AUTO)
        }


        public static func raw(_ input: Source, codec: RawCodec) -> Self {
            Self(media: .raw(input), codec: codec.value)
        }

        public static func png(_ input: Source, codec: PNGCodec) -> Self {
            Self(media: .png(input), codec: codec.value)
        }

        public static func audio(_ input: Source, codec: AudioCodec) -> Self {
            Self(media: .audio(input), codec: codec.value)
        }

        /// A video without separate audio is always carried unchanged.
        public static func video(_ input: Source, codec: RawCodec) -> Self {
            Self(media: .video(input), codec: codec.value)
        }

        /// The codec applies only to the separate audio track.
        public static func video(_ input: Source, audio: Source, codec: AudioCodec) -> Self {
            Self(media: .video(input, audio: audio), codec: codec.value)
        }
    }

    /// Exact packet length before sealing, without writing a packet.
    public static func packetSize(for media: Media<URL>) throws -> Int64 {
        try packetSize(for: media, receiver: .all)
    }

    public static func packetSize(for media: Media<URL>, receiver: Receiver) throws -> Int64 {
        try packetSize(for: Selection(media: media, codec: WT_CODEC_AUTO), receiver: receiver)
    }

    public static func packetSize(for selection: Selection<URL>, receiver: Receiver = .all) throws -> Int64 {
        try checkVersion()
        let p = selection.media.parts
        let source = try pathBytes(p.main)
        let sound = try p.audio.map(pathBytes) ?? []
        var length = 0
        let code = source.withUnsafeBufferPointer { main in
            sound.withUnsafeBufferPointer { audio in
                wt_packet_size_with_codec(p.kind, selection.codec, receiver.rawValue, main.baseAddress, main.count,
                                          audio.isEmpty ? nil : audio.baseAddress, audio.count, &length)
            }
        }
        try check(code)
        return Int64(length)
    }

    public static func compress(_ media: Media<URL>, to packet: URL) throws {
        try compress(media, to: packet, receiver: .all)
    }

    public static func compress(_ media: Media<URL>, to packet: URL, receiver: Receiver) throws {
        try compress(Selection(media: media, codec: WT_CODEC_AUTO), to: packet, receiver: receiver)
    }

    public static func compress(_ selection: Selection<URL>, to packet: URL, receiver: Receiver = .all) throws {
        let p = selection.media.parts
        try compress(kind: p.kind, input: p.main, audio: p.audio, output: packet,
                     codec: selection.codec, receiver: receiver)
    }

    public static func compress(_ media: Media<Data>) throws -> Data {
        try compress(media, receiver: .all)
    }

    public static func compress(_ media: Media<Data>, receiver: Receiver) throws -> Data {
        try compress(Selection(media: media, codec: WT_CODEC_AUTO), receiver: receiver)
    }

    public static func compress(_ selection: Selection<Data>, receiver: Receiver = .all) throws -> Data {
        let p = selection.media.parts
        return try compress(kind: p.kind, input: p.main, audio: p.audio ?? Data(),
                            codec: selection.codec, receiver: receiver)
    }

    public static func compress(_ media: Media<UnsafeRawBufferPointer>) throws -> Data {
        try compress(media, receiver: .all)
    }

    public static func compress(_ media: Media<UnsafeRawBufferPointer>, receiver: Receiver) throws -> Data {
        try compress(Selection(media: media, codec: WT_CODEC_AUTO), receiver: receiver)
    }

    public static func compress(_ selection: Selection<UnsafeRawBufferPointer>, receiver: Receiver = .all) throws -> Data {
        let p = selection.media.parts
        return try compress(kind: p.kind, borrowed: p.main, audio: p.audio, codec: selection.codec, receiver: receiver)
    }

    /// Typed alternative to the original tuple API.
    public static func restore(_ packet: Data) throws -> Media<Data> {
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

extension WinkTransfer.Media: Sendable where Source: Sendable {}
extension WinkTransfer.Selection: Sendable where Source: Sendable {}
