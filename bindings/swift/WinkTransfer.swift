import Foundation
import CWinkTransfer

public enum WinkError: Error { case abiVersion, native(Int32), invalidBuffer, invalidPath }
public enum WinkTransfer {
    private static func checkVersion() throws { if wt_version() != 1 { throw WinkError.abiVersion } }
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
        try input.withUnsafeBytes { main in
            try audio.withUnsafeBytes { sound in
                try compress(kind: kind, borrowed: main, audio: sound)
            }
        }
    }
    /// Input pointers are borrowed synchronously and never retained.
    public static func compress(kind: UInt32, borrowed: UnsafeRawBufferPointer,
                                audio: UnsafeRawBufferPointer? = nil) throws -> Data {
        try checkVersion()
        var output = WtBuffer(data: nil, len: 0)
        defer { wt_free(&output) }
        let code = wt_pack(kind, borrowed.bindMemory(to: UInt8.self).baseAddress, borrowed.count,
                           audio?.bindMemory(to: UInt8.self).baseAddress, audio?.count ?? 0, &output)
        guard code == 0 else { throw WinkError.native(code) }
        return try take(&output)
    }
    public static func decompress(_ packet: Data) throws -> (kind: UInt32, main: Data, audio: Data) {
        try unpack(packet)
    }
    private static func pathBytes(_ url: URL) throws -> [UInt8] {
        guard url.isFileURL, url.host == nil || url.host == "" || url.host == "localhost" else {
            throw WinkError.invalidPath
        }
        let path = url.path
        guard path.hasPrefix("/"), !path.utf8.contains(0) else { throw WinkError.invalidPath }
        return Array(path.utf8)
    }
    public static func compress(kind: UInt32, input: URL, audio: URL? = nil, output: URL) throws {
        try checkVersion()
        let source = try pathBytes(input), destination = try pathBytes(output)
        let sound = try audio.map { try pathBytes($0) }
        let code = source.withUnsafeBufferPointer { main in
            destination.withUnsafeBufferPointer { target in
                if let sound = sound {
                    return sound.withUnsafeBufferPointer { bytes in
                        wt_compress_file(kind, main.baseAddress, main.count,
                                         bytes.baseAddress, bytes.count, target.baseAddress, target.count)
                    }
                }
                return wt_compress_file(kind, main.baseAddress, main.count,
                                        nil, 0, target.baseAddress, target.count)
            }
        }
        guard code == 0 else { throw WinkError.native(code) }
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
        guard code == 0 else { throw WinkError.native(code) }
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
        guard code == 0 else { throw WinkError.native(code) }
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

        fileprivate var parts: (kind: UInt32, main: Source, audio: Source?) {
            switch self {
            case .raw(let main): return (0, main, nil)
            case .png(let main): return (1, main, nil)
            case .audio(let main): return (2, main, nil)
            case .video(let main, let audio): return (3, main, audio)
            }
        }
    }

    /// Exact packet length before sealing, without writing a packet.
    public static func packetSize(for media: Media<URL>) throws -> Int64 {
        try checkVersion()
        let p = media.parts
        let source = try pathBytes(p.main)
        let sound = try p.audio.map(pathBytes) ?? []
        var length = 0
        let code = source.withUnsafeBufferPointer { main in
            sound.withUnsafeBufferPointer { audio in
                wt_packet_size(p.kind, main.baseAddress, main.count, audio.baseAddress, audio.count, &length)
            }
        }
        guard code == 0 else { throw WinkError.native(code) }
        return Int64(length)
    }

    public static func compress(_ media: Media<URL>, to packet: URL) throws {
        let p = media.parts
        try compress(kind: p.kind, input: p.main, audio: p.audio, output: packet)
    }

    public static func compress(_ media: Media<Data>) throws -> Data {
        let p = media.parts
        return try compress(kind: p.kind, input: p.main, audio: p.audio ?? Data())
    }
}
extension WinkTransfer.Media: Sendable where Source: Sendable {}


extension WinkTransfer {
    public static func compress(_ media: Media<UnsafeRawBufferPointer>) throws -> Data {
        let p = media.parts
        return try compress(kind: p.kind, borrowed: p.main, audio: p.audio)
    }

    /// Typed alternative to the original tuple API.
    public static func restore(_ packet: Data) throws -> Media<Data> {
        let decoded = try decompress(packet)
        switch decoded.kind {
        case 0: return .raw(decoded.main)
        case 1: return .png(decoded.main)
        case 2: return .audio(decoded.main)
        case 3: return .video(decoded.main, audio: decoded.audio.isEmpty ? nil : decoded.audio)
        default: throw WinkError.invalidBuffer
        }
    }
}
