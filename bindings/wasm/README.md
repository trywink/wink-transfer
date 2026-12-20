# Wink Transfer for the web

Use a dedicated module worker on HTTPS or localhost. Each input must already exist in the root of the origin private file system (OPFS). Close its writer before compressing it. Use separate files for video and audio.

## Run the example

The [worker test](example.worker.mjs) generates a 512 × 256 PNG, compresses it, restores it and checks the media type, dimensions and every RGBA channel. It removes its OPFS files after the test. Use a recent Chrome browser and Python 3. Run either set of commands from the repository root.

### With a prebuilt package

Put the matching `wink-transfer-web-<version>.tgz` in your Downloads folder. Replace the example version with the one you downloaded.

```sh
version=0.1.0
demo=$(mktemp -d)
tar -xzf "$HOME/Downloads/wink-transfer-web-$version.tgz" --strip-components=1 -C "$demo"
cp bindings/wasm/example.html bindings/wasm/example.worker.mjs "$demo/"
python3 -m http.server 8080 --bind 127.0.0.1 --directory "$demo"
```

### From source

Install Rust with rustup, then build the WebAssembly module.

```sh
rustup target add wasm32-unknown-unknown
cargo build --locked --release --target wasm32-unknown-unknown
demo=$(mktemp -d)
cp bindings/wasm/example.html bindings/wasm/example.worker.mjs "$demo/"
cp bindings/wasm/index.mjs "$demo/"
mkdir -p "$demo/internal"
cp bindings/wasm/internal/wink.mjs "$demo/internal/"
cp target/wasm32-unknown-unknown/release/wink_transfer.wasm "$demo/"
python3 -m http.server 8080 --bind 127.0.0.1 --directory "$demo"
```

### Check the result

Open [the test page](http://127.0.0.1:8080/example.html). **PASS · Pixels match** appears above the restored preview with the PNG and packet sizes. **FAIL** shows the error. Reload to rerun. Press Ctrl+C to stop the server.

For browser automation, wait for `#status[data-result="pass"]` or `#status[data-result="fail"]` and assert that the result is `pass`.

## Build and serve

From the repository root, build the WebAssembly module and copy the runtime and TypeScript declarations into your app's static directory.

```sh
rustup target add wasm32-unknown-unknown
cargo build --locked --release --target wasm32-unknown-unknown
mkdir -p public/wink/internal
cp bindings/wasm/index.mjs bindings/wasm/index.d.mts public/wink/
cp bindings/wasm/internal/wink.mjs public/wink/internal/
cp target/wasm32-unknown-unknown/release/wink_transfer.wasm public/wink/
```

Serve the modules as JavaScript and the binary as `application/wasm`. Import only `index.mjs` from your app. Keep the `internal/` subdirectory intact.

## Compress and restore

Place this worker beside `index.mjs`. The app supplies an existing OPFS file named `capture.png`.

```js
import { loadWinkTransfer, Media, MediaKind } from './index.mjs';

const transfer = await loadWinkTransfer(new URL('./wink_transfer.wasm', import.meta.url));
const packet = await transfer.compress(Media.png('capture.png'));
const restored = await transfer.restore(packet);
if (restored.kind !== MediaKind.PNG) throw Error('Expected PNG');
self.postMessage({ packet: packet.name, image: restored.input });
```

Use `TransferPacket.open('received.wnkt')` to reference a packet saved by another client. Opening wraps the filename. Restoration validates the packet. Await each operation before starting the next one on the same instance.

| Input | Factory |
| --- | --- |
| Arbitrary file | `Media.raw('report.pdf')` |
| PNG | `Media.png('capture.png')` |
| JPEG | `Media.jpeg('sample.jpeg')` |
| HEIC | `Media.heic('sample.heic')` |
| WebP | `Media.webp('sample.webp')` |
| WAV | `Media.wav('sample.wav')` |
| MOV | `Media.mov('sample.mov')` |
| AAC in M4A | `Media.audio('voice.m4a')` |
| Prepared MP4 track with optional separate audio | `Media.video('clip.mp4', 'voice.m4a')` |

Automatic selection is the default. Import `Codec` from `./index.mjs` to choose a codec or restrict selection to codecs supported by the receiver.

```js
const packet = await transfer.compress(Media.png('capture.png'), {
  codec: Codec.WEBP_LOSSLESS,
  receiver: [Codec.ORIGINAL, Codec.WEBP_LOSSLESS],
});
```

JPEG, HEIC, WebP, WAV and MOV preserve the entire file byte for byte. They support `AUTO`, `ORIGINAL` and `BROTLI9`. The WebP file factory differs from the `WEBP_LOSSLESS` transform for PNG. Explicit compression can fail with `WinkErrorCode.NO_GAIN` when it saves no space. See [codec selection](../../docs/CODECS.md) for details.

The caller owns all files. Remove generated files using `root.removeEntry(name)` after the last consumer finishes. Track `packet.name`, `restored.input` and any `restored.audio`. Obtain `root` with `await navigator.storage.getDirectory()`.

## Large files

Use the same file API for any size within your OPFS quota. Keep space for the source, packet and restored tracks. Combined inputs above 64 MiB stream in 4 MiB blocks.

Large PNG and MP4 files travel unchanged. For MP4 with separate audio, codec selection applies to the audio track alone. Automatic selection can store individual blocks unchanged. Forced Brotli requires savings on every selected block, including the final partial block. The separate lossy JPEG operation still decodes a whole image before packaging.

## Opt in to a lossy JPEG

```js
const packet = await transfer.compressAsJpeg(Media.webp('photo.webp'), { quality: 0.8 });
const jpeg = await transfer.restore(packet);
```

Only `compressAsJpeg` requests lossy encoding. Supply a quality from 0 to 1 and an opaque, still JPEG, HEIC or WebP image. The browser decodes the image in memory and chooses the JPEG encoder settings. The restored file is the JPEG derivative. Keep the original if you need its pixels, metadata, color profile or additional frames. The output may be larger. Unsupported decoders (especially HEIC), missing worker canvas support and transparency cause errors. Ordinary `compress` never requests this conversion.

For lossy audio or video, encode tracks externally and save the results in OPFS. Use `Media.audio('voice.m4a')` for AAC or `Media.video('clip.mp4', 'voice.m4a')` for separate video and audio tracks. Restore returns the prepared tracks. Your app handles muxing.

## Verify

Run `tsc --strict --exactOptionalPropertyTypes --noEmit --module nodenext --lib es2022,dom bindings/wasm/index.test.mts` from the repository root. For a browser round trip, serve `index.worker.mjs` alongside the runtime, start it as a module worker and post the absolute WASM URL as a string. It replies with `passed` on success and removes its test files.

For the large-file test, serve `stream.worker.mjs` the same way on a fresh test origin with 300 MiB free. It checks the 64 MiB boundary, a compressed WAV payload, malformed packets, failed compression cleanup and separate video and audio tracks. It reports the WAV packet size and SHA-256 digest.
