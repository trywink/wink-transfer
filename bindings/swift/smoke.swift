// Linux smoke test from the repository root
// CARGO_TARGET_DIR=target-linux cargo build --locked --release -j2
// swiftc -package-name WinkTransfer -I bindings/swift/Sources/CWinkTransfer bindings/swift/Sources/WinkTransferBridge/*.swift bindings/swift/smoke.swift -L target-linux/release -lwink_transfer -o target-linux/swift-smoke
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
  try WinkTransfer.compress(.raw(input), to: packet)
  guard case .raw = try WinkTransfer.restoreFile(packet, to: output) else { fatalError("Expected raw") }
  let decoded = try Data(contentsOf: output.appendingPathComponent("main"))
  precondition(decoded == payload)
  do { try WinkTransfer.compress(.raw(input), to: packet); fatalError("Clobbered output") } catch is WinkError {}
  print("Swift path smoke passed")
 }
}
