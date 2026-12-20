# Wink Transfer for the web

Use a dedicated module worker on HTTPS or localhost. Each input must already exist in the root of the origin private file system (OPFS). Close its writer before compressing it. Use separate files for video and audio.

## Build and serve

From the repository root, build the WebAssembly module and copy the runtime and TypeScript declarations into your app's static directory.

```sh
rustup target add wasm32-unknown-unknown
cargo build --locked --release --target wasm32-unknown-unknown
mkdir -p public/wink
cp bindings/wasm/index.{mjs,d.mts} bindings/wasm/wink.{mjs,d.mts} public/wink/
cp target/wasm32-unknown-unknown/release/wink_transfer.wasm public/wink/
```

These copy commands use Bash or Zsh. Serve the modules as JavaScript and the binary as `application/wasm`. Import only `index.mjs` from your app. Keep the low-level adapter beside it.

## Compress and restore

Place this worker beside `index.mjs`. The app supplies an existing OPFS file named `capture.png`.

```js
import { loadWinkTransfer, Media } from './index.mjs';

const transfer = await loadWinkTransfer(new URL('./wink_transfer.wasm', import.meta.url));
const packet = await transfer.compress(Media.png('capture.png'));
const restored = await transfer.restore(packet);
self.postMessage({ packet: packet.name, image: restored.input });
```

Use `TransferPacket.open('received.wnkt')` to reference a packet saved by another client. Opening wraps the filename. Restoration validates the packet. Await each operation before starting the next one on the same instance.

| Input | Factory |
| --- | --- |
| Arbitrary file | `Media.raw('report.pdf')` |
| PNG | `Media.png('capture.png')` |
| AAC in M4A | `Media.audio('voice.m4a')` |
| Prepared MP4 track with optional separate audio | `Media.video('clip.mp4', 'voice.m4a')` |

Automatic selection is the default. To limit it to the receiver's capabilities, import `Codec` and pass `{ ...Media.png('capture.png'), receiver: [Codec.ORIGINAL, Codec.WEBP_LOSSLESS] }`. See [codec selection](../../docs/CODECS.md) for explicit choices and errors.

The caller owns all files. Remove generated files using `root.removeEntry(name)` after the last consumer finishes. Track `packet.name`, `restored.input` and any `restored.audio`. Obtain `root` with `await navigator.storage.getDirectory()`.

## Verify

Run `tsc --strict --exactOptionalPropertyTypes --noEmit --module nodenext --lib es2022,dom bindings/wasm/index.test.mts` from the repository root. For a browser round trip, serve `index.worker.mjs` alongside the runtime, start it as a module worker and post the absolute WASM URL as a string. It replies with `passed` on success and removes its test files.
