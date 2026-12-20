// Linux smoke test from the repository root
// CARGO_TARGET_DIR=target-linux cargo build --locked --release -j2
// swiftc -I bindings/swift bindings/swift/WinkTransfer.swift bindings/swift/smoke.swift -L target-linux/release -lwink_transfer -o target-linux/swift-smoke
// LD_LIBRARY_PATH="$PWD/target-linux/release${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" target-linux/swift-smoke

import Foundation
@main struct Smoke {
 static func main() throws {
  let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: root) }
  let input = root.appendingPathComponent("original 🎬"), packet = root.appendingPathComponent("packet"), output = root.appendingPathComponent("decoded")
  let payload = Data([1, 2, 3, 4])
  try payload.write(to: input)
  try WinkTransfer.compress(kind: 0, input: input, output: packet)
  let kind = try WinkTransfer.decompress(packet, to: output)
  precondition(kind == 0)
  let decoded = try Data(contentsOf: output.appendingPathComponent("main"))
  precondition(decoded == payload)
  do { try WinkTransfer.compress(kind: 0, input: input, output: packet); fatalError("Clobbered output") } catch is WinkError {}
  print("Swift path smoke passed")
 }
}
