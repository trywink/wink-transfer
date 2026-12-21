// Run from a dedicated module worker on a fresh conformance origin.
// Post {wasmUrl, fixtureUrl} where fixtureUrl ends with "/" and serves
// tone.wav and h264-sound.mov from the shared conformance fixtures.
import {loadWinkTransfer, Media, MediaKind, WinkError, WinkErrorCode} from './index.mjs';

async function verify({wasmUrl, fixtureUrl}) {
  const api = await loadWinkTransfer(wasmUrl);
  const capabilities = await api.capabilities();
  const root = await navigator.storage.getDirectory();
  const files = new Set();
  const results = [];
  try {
    for (const name of ['tone.wav', 'h264-sound.mov']) {
      const response = await fetch(new URL(name, fixtureUrl));
      if (!response.ok) throw Error('Missing fixture ' + name);
      const handle = await root.getFileHandle(name, {create: true});
      files.add(name);
      await response.body.pipeTo(await handle.createWritable());
    }
    const audio = Media.wav('tone.wav');
    const movie = Media.mov('h264-sound.mov');
    for (const [profile, convert, media] of [
      ['aac', api.compressAsAac, audio],
      ['h264', api.compressAsH264, movie],
      ['hevc', api.compressAsHevc, movie],
    ]) {
      const supported = capabilities[profile] && capabilities.aac;
      try {
        const packet = await convert(media);
        files.add(packet.name);
        if (!supported) throw Error('Unavailable encoder used');
        const restored = await api.restore(packet);
        files.add(restored.input);
        if (restored.kind !== (media === audio ? MediaKind.AUDIO : MediaKind.VIDEO) || restored.audio)
          throw Error('Unexpected track layout');
        const file = await (await root.getFileHandle(restored.input)).getFile();
        if (await file.slice(4, 8).text() !== 'ftyp') throw Error('Missing MP4 header');
        results.push({profile, file});
      } catch (error) {
        if (supported || !(error instanceof WinkError) || error.code !== WinkErrorCode.CODEC_UNAVAILABLE)
          throw error;
        results.push({profile, error: error.code});
      }
    }
    // Return portable blobs for independent decoding after OPFS cleanup.
    for (const result of results) {
      if (result.file) result.file = new Blob([await result.file.arrayBuffer()]);
    }
    return {capabilities, results};
  } finally {
    for (const name of files) await root.removeEntry(name);
  }
}
self.onmessage = async ({data}) => {
  try { self.postMessage(await verify(data)); }
  catch (error) { self.postMessage({error: String(error), stack: error.stack}); }
};
