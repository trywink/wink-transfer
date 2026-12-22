# Wink Transfer for the web

Use the [web release archive](https://github.com/trywink/wink-transfer/releases) for a standalone browser test or an app. Download the archive to run the example.

```sh
curl -fLO https://github.com/trywink/wink-transfer/releases/download/0.1.3/wink-transfer-web-0.1.3.tgz
```

## Run the example

From the directory containing the archive, extract it and serve it locally with Python 3.

```sh
mkdir -p wink
tar -xzf wink-transfer-web-0.1.3.tgz --strip-components=1 -C wink
python3 -m http.server 8080 --bind 127.0.0.1 --directory wink
```

Open [the test page](http://127.0.0.1:8080/example.html). The [worker](example.worker.mjs) generates a 512 × 256 PNG, compresses it, restores it, compares every pixel and removes its temporary files. **PASS · Pixels match** appears above the restored preview. **FAIL** shows the error. Reload to rerun or press Ctrl+C in the terminal to stop the server.

For automation, wait for `#status[data-result="pass"]` or `#status[data-result="fail"]` and assert that the result is `pass`.

## Vite

Install the release directly in your Vite project.

```sh
npm install https://github.com/trywink/wink-transfer/releases/download/0.1.3/wink-transfer-web-0.1.3.tgz
```

### Compress a Blob without storage

Use `compressBlob` for a nonempty `Blob` or `File` up to 64 MiB. It returns a WNKT1 packet as a `Blob` without accessing OPFS. Run this in a worker to keep the UI responsive.

```js
import { loadWinkTransfer, MediaKind } from '@trywink/transfer';
import wasmUrl from '@trywink/transfer/wink_transfer.wasm?url';

const transfer = await loadWinkTransfer(wasmUrl);
self.onmessage = async ({ data: screenshot }) => {
  const packet = await transfer.compressBlob(MediaKind.PNG, screenshot);
  self.postMessage(packet);
};
```

Choose `MediaKind.PNG` for PNG pixels, `MediaKind.AUDIO` for M4A, or `MediaKind.RAW` to preserve the exact bytes of any file. The optional third argument takes the same `codec` and `receiver` options as `compress`. Compare the complete packet size with the source if you can also send the original file. The packet adds a 36-byte header.

### Compress and restore files

Use a dedicated module worker on HTTPS or localhost for the file API. Before starting it, save `capture.png` in the root of the origin private file system (OPFS) and close its writer. Create `transfer.worker.js` beside your app entry point.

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

For a packet from an untrusted sender, [set a maximum](https://github.com/trywink/wink-transfer#restore-untrusted-packets) with `transfer.restore(packet, { maxOutputBytes: limit })`.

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

Automatic selection can also use `Codec.PNG_EXACT` for eligible PNGs with an iDOT chunk and `Codec.DELTA_PCM` for canonical 16-bit PCM WAVs. Both restore the original bytes and require a file of at most 64 MiB. Omit them from an explicit receiver list for older peers.

The caller owns all files. Remove generated files using `root.removeEntry(name)` after the last consumer finishes. Track `packet.name`, `restored.input` and any `restored.audio`. Obtain `root` with `await navigator.storage.getDirectory()`.

## Large files

Use the same file API for any size within your OPFS quota. Keep space for the source, packet and restored tracks. Combined inputs above 64 MiB stream in 4 MiB blocks.

Large PNG and MP4 files travel unchanged. Large WAVs use Brotli or unchanged blocks. For MP4 with separate audio, codec selection applies to the audio track alone. Automatic selection can store individual blocks unchanged. Forced Brotli requires savings on every selected block, including the final partial block. The separate lossy JPEG operation still decodes a whole image before packaging.

## Opt in to a lossy conversion

Ordinary `compress` never requests a lossy conversion. Each method below creates a packet containing a derivative. Restoring it returns that derivative. Keep the original if you need the exact content, metadata or color profile. Output can be larger than input.

| Method | Input | Restored file |
| --- | --- | --- |
| `compressAsJpeg` | Opaque JPEG, HEIC or WebP still | JPEG at the requested quality (0 to 1) |
| `compressAsAac` | WAV | M4A with AAC audio targeting 128 kb/s |
| `compressAsH264` | MOV | MP4 with H.264 video targeting 900 kb/s |
| `compressAsHevc` | MOV | MP4 with HEVC video targeting 900 kb/s |

Use `capabilities()` to check the browser's encoders. For a movie with audio, check both the video encoder and AAC. A silent movie only needs the video encoder. The converted MP4 includes its audio track, encoded as AAC.

```js
const available = await transfer.capabilities();
if (available.h264 && available.aac) {
  const packet = await transfer.compressAsH264(Media.mov('recording.mov'));
  const mp4 = await transfer.restore(packet);
  self.postMessage({ video: mp4.input, packet: packet.name });
}
```

```js
const jpegPacket = await transfer.compressAsJpeg(Media.webp('photo.webp'), { quality: 0.8 });
const audioPacket = await transfer.compressAsAac(Media.wav('voice.wav'));
const videoPacket = await transfer.compressAsHevc(Media.mov('silent.mov'));
```

The check uses representative profiles. Support also depends on the input decoder, image dimensions, audio format and device. Handle `WinkErrorCode.CODEC_UNAVAILABLE` at conversion time. For example, a browser may encode JPEG but lack an HEIC decoder. If a track cannot be converted, the operation fails instead of silently dropping it. Use a single video track and at most one audio track.

Audio and video use native WebCodecs. The package includes a separate [Mediabunny module](https://github.com/Vanilagy/mediabunny) under MPL-2.0 for container handling. Keep its license and source notice when redistributing the app. The release includes both in `internal/`.
