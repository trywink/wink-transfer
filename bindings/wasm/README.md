# Wink Transfer for the web

Use the [web release archive](https://github.com/trywink/wink-transfer/releases) for a standalone browser test or an app. Replace `1.2.3` below with the release version. Download the archive to run the example.

```sh
curl -fLO https://github.com/trywink/wink-transfer/releases/download/1.2.3/wink-transfer-web-1.2.3.tgz
```

## Run the example

From the directory containing the archive, extract it and serve it locally with Python 3.

```sh
mkdir -p wink
tar -xzf wink-transfer-web-1.2.3.tgz --strip-components=1 -C wink
python3 -m http.server 8080 --bind 127.0.0.1 --directory wink
```

Open [the test page](http://127.0.0.1:8080/example.html). The [worker](example.worker.mjs) generates a 512 × 256 PNG, compresses it, restores it, compares every pixel and removes its temporary files. **PASS · Pixels match** appears above the restored preview. **FAIL** shows the error. Reload to rerun or press Ctrl+C in the terminal to stop the server.

For automation, wait for `#status[data-result="pass"]` or `#status[data-result="fail"]` and assert that the result is `pass`.

## Vite

Install the release directly in your Vite project.

```sh
npm install https://github.com/trywink/wink-transfer/releases/download/1.2.3/wink-transfer-web-1.2.3.tgz
```

Wink Transfer uses a dedicated module worker on HTTPS or localhost. Before starting it, save `capture.png` in the root of the origin private file system (OPFS) and close its writer. Create `transfer.worker.js` beside your app entry point.

```js
import { loadWinkTransfer, Media, MediaKind } from '@trywink/transfer';
import wasmUrl from '@trywink/transfer/wink_transfer.wasm?url';

async function run() {
  const transfer = await loadWinkTransfer(wasmUrl);
  const packet = await transfer.compress(Media.png('capture.png'));
  const restored = await transfer.restore(packet);
  if (restored.kind !== MediaKind.PNG) throw Error('Expected PNG');
  self.postMessage({ packet: packet.name, image: restored.input });
}

run().catch(error => self.postMessage({ error: String(error) }));
```

Start the worker from your entry point.

```js
const worker = new Worker(new URL('./transfer.worker.js', import.meta.url), { type: 'module' });
worker.onmessage = ({ data }) => {
  worker.terminate();
  if (data.error) throw Error(data.error);
  console.log(data.packet, data.image);
};
```

## Static hosting

Serve the extracted `wink/` directory from your site. Keep the `internal/` subdirectory intact. Serve `.mjs` as JavaScript and `.wasm` as `application/wasm`. Replace the two Vite imports in the worker above with these lines.

```js
import { loadWinkTransfer, Media, MediaKind } from '/wink/index.mjs';
const wasmUrl = '/wink/wink_transfer.wasm';
```

## Compress and restore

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

`Media` describes the input file and any separate audio track. Omit the second argument for automatic selection. To choose a codec or restrict selection to the receiver’s capabilities, import `Codec` alongside `Media` and pass options as the second argument of `compress`. Passing `codec` or `receiver` on the media object raises a `TypeError`.

```js
const packet = await transfer.compress(Media.png('capture.png'), {
  codec: Codec.WEBP_LOSSLESS,
  receiver: [Codec.UNCOMPRESSED, Codec.WEBP_LOSSLESS],
});
```

JPEG, HEIC, WebP, WAV and MOV preserve the entire file byte for byte. They support `DEFAULT`, `UNCOMPRESSED` and `BROTLI9`. The WebP file factory differs from the `WEBP_LOSSLESS` transform for PNG. Explicit compression can fail with `WinkErrorCode.NO_GAIN` when it saves no space.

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
