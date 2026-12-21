import Foundation
import WinkTransfer

struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { description = message }
}

func leaf(_ value: String) throws -> String {
    guard !value.isEmpty, !value.contains("/"), value != ".", value != ".." else {
        throw Failure("Invalid name: \(value)")
    }
    return value
}

struct Sample {
    let id: String
    let media: Media
    let codec: Codec

    init(_ row: Substring, input: URL) throws {
        let fields = row.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        guard (4...5).contains(fields.count), fields[1] == "video" || fields[3] == "-" else {
            throw Failure("Invalid case: \(row)")
        }
        switch fields.count == 5 ? fields[4] : "default" {
        case "default": codec = .default
        case "uncompressed": codec = .uncompressed
        case "webp": codec = .webPLossless
        case "delta": codec = .deltaBrotli6
        case "brotli": codec = .brotli9
        case "png-exact": codec = .pngExact
        case "delta-pcm": codec = .deltaPcm
        default: throw Failure("Unknown codec in \(row)")
        }
        id = try leaf(fields[0])
        let source = input.appendingPathComponent(try leaf(fields[2]))
        switch fields[1] {
        case "png": media = .png(source)
        case "jpeg": media = .jpeg(source)
        case "heic": media = .heic(source)
        case "webp": media = .webp(source)
        case "wav": media = .wav(source)
        case "audio": media = .audio(source)
        case "mov": media = .mov(source)
        case "video" where fields[3] == "-": media = .video(source)
        case "video": media = .videoWithAudio(source, audio: input.appendingPathComponent(try leaf(fields[3])))
        default: throw Failure("Unknown media kind: \(fields[1])")
        }
    }

    func verify(_ decoded: Media) throws {
        switch (media, decoded) {
        case (.png, .png), (.jpeg, .jpeg), (.heic, .heic), (.webp, .webp), (.wav, .wav),
             (.audio, .audio), (.mov, .mov), (.video, .video), (.videoWithAudio, .videoWithAudio):
            return
        default: throw Failure("Incorrect restored media kind for \(id)")
        }
    }
}

func run() throws {
    let args = CommandLine.arguments
    guard args.count == 4, args[1].hasPrefix("/"), ["encode", "decode"].contains(args[2]) else {
        throw Failure("Usage: TransferConformance /absolute/root encode|decode ID")
    }
    let root = URL(fileURLWithPath: args[1], isDirectory: true)
    let id = try leaf(args[3])
    let input = root.appendingPathComponent("input")
    let packets = root.appendingPathComponent("packets")
    let manifest = try String(contentsOf: input.appendingPathComponent("cases.tsv"), encoding: .utf8)
    let samples = try manifest.split(whereSeparator: { $0.isNewline }).map { try Sample($0, input: input) }
    guard !samples.isEmpty else { throw Failure("No samples") }
    let fm = FileManager.default
    let senders = try args[2] == "encode" ? [id] : fm.contentsOfDirectory(
        at: packets, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles
    ).filter { try $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true }
        .map { $0.lastPathComponent }.sorted()
    guard !senders.isEmpty else { throw Failure("No packet senders") }

    for sender in senders {
        let folder = packets.appendingPathComponent(sender)
        let restored = root.appendingPathComponent("restored").appendingPathComponent(id).appendingPathComponent(sender)
        try fm.createDirectory(at: args[2] == "encode" ? folder : restored, withIntermediateDirectories: true)
        for sample in samples {
            let file = folder.appendingPathComponent(sample.id + ".wnkt")
            do {
                if args[2] == "encode" {
                    _ = try WinkTransfer.compress(sample.media, to: file, codec: sample.codec)
                } else {
                    let packet = TransferPacket(file: file)
                    try sample.verify(WinkTransfer.restore(packet, to: restored.appendingPathComponent(sample.id)))
                }
            } catch { throw Failure("\(args[2]) \(sender)/\(sample.id): \(error)") }
        }
        print("\(id) \(args[2]) \(sender): \(samples.count) cases")
    }
}

do { try run() } catch {
    FileHandle.standardError.write(Data("\(error)\n".utf8))
    exit(1)
}
