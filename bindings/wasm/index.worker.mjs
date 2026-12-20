import { MediaKind, Codec, Media, TransferPacket, loadWinkTransfer } from './index.mjs';

async function verify(url) {
  const api = await loadWinkTransfer(url);
  const root = await navigator.storage.getDirectory();
  const names = new Set();
  const remember = name => { names.add(name); return name; };
  const read = async name => (await (await root.getFileHandle(name)).getFile()).text();
  const input = remember(crypto.randomUUID());
  try {
    const audio = remember(crypto.randomUUID());
    const text = 'test'.repeat(1024);
    for (const name of [input, audio]) {
      const file = await root.getFileHandle(name, { create: true });
      const writer = await file.createWritable();
      await writer.write(text);
      await writer.close();
    }
    for (const media of [Media.raw(input), Media.png(input), Media.audio(input), Media.video(input, audio)]) {
      const packet = await api.compress(media, {codec: Codec.UNCOMPRESSED});
      const restored = await api.restore(TransferPacket.open(remember(packet.name)));
      remember(restored.input);
      if (restored.audio) remember(restored.audio);
      if (restored.kind !== media.kind || await read(restored.input) !== text ||
          !!media.audio !== !!restored.audio || (restored.audio && await read(restored.audio) !== text))
        throw Error('Round trip failed');
    }
    for (const factory of [Media.jpeg, Media.heic, Media.webp, Media.wav, Media.mov]) {
      const media = factory(input);
      for (const codec of [Codec.DEFAULT, Codec.UNCOMPRESSED, Codec.BROTLI9]) {
        const packet = await api.compress(media, {codec});
        remember(packet.name);
        const restored = await api.restore(packet);
        remember(restored.input);
        if (restored.kind !== media.kind || await read(restored.input) !== text)
          throw Error(`Round trip failed for ${media.kind} with ${codec}`);
      }
    }
    const canvas = new OffscreenCanvas(48, 32);
    const ctx = canvas.getContext('2d');
    ctx.fillStyle = '#ff3983';
    ctx.fillRect(0, 0, 48, 32);
    const webp = await canvas.convertToBlob({type: 'image/webp'});
    if (webp.type !== 'image/webp') throw Error('Test requires WebP encoding');
    const picture = remember(crypto.randomUUID() + '.webp');
    const handle = await root.getFileHandle(picture, {create: true});
    await webp.stream().pipeTo(await handle.createWritable());
    const derivative = await api.compressAsJpeg(Media.webp(picture), {quality: 0.75});
    remember(derivative.name);
    const jpeg = await api.restore(derivative);
    const file = await (await root.getFileHandle(remember(jpeg.input))).getFile();
    const signature = new Uint8Array(await file.slice(0, 2).arrayBuffer());
    const image = await createImageBitmap(file);
    if (jpeg.kind !== MediaKind.JPEG || signature[0] !== 255 || signature[1] !== 216 ||
        image.width !== 48 || image.height !== 32) throw Error('Invalid JPEG derivative');
    image.close();
    const original = await api.compress(Media.webp(picture));
    remember(original.name);
    const exact = await api.restore(original);
    const preserved = await (await root.getFileHandle(remember(exact.input))).getFile();
    const expected = new Uint8Array(await webp.arrayBuffer());
    const actual = new Uint8Array(await preserved.arrayBuffer());
    if (exact.kind !== MediaKind.WEBP || expected.length !== actual.length ||
        !expected.every((byte, i) => byte === actual[i])) throw Error('Automatic encoding changed WebP');
    ctx.clearRect(0, 0, 8, 8);
    await (await canvas.convertToBlob({type: 'image/webp'})).stream().pipeTo(await handle.createWritable());
    await api.compressAsJpeg(Media.webp(picture), {quality: 0.8}).then(
      () => { throw Error('Transparency lost'); },
      error => { if (!error.message.includes('opaque')) throw error; }
    );
    for (const quality of [undefined, NaN, -1, 1.1]) {
      try { await api.compressAsJpeg(Media.webp(picture), {quality}); }
      catch (error) { if (error instanceof RangeError) continue; throw error; }
      throw Error('Invalid JPEG quality accepted');
    }
    for (const run of [() => api.compress({...Media.png(input), codec: Codec.DEFAULT}),
                       () => api.compress({...Media.wav(input), receiver: [Codec.UNCOMPRESSED]}),
                       () => api.compress({...Media.png(input), codec: undefined}, {codec: Codec.DEFAULT}),
                       () => api.compressAsJpeg({...Media.webp(picture), receiver: []}, {quality: 0.8}),
                       () => api.compress(Media.png(input), new Uint8Array(1)),
                       () => api.compress({kind: 'raw', input: new Uint8Array(1)}),
                       () => api.restore(new Uint8Array(1)), () => TransferPacket.open('../file')]) {
      try { await run(); } catch (error) { if (error instanceof TypeError) continue; throw error; }
      throw Error('Invalid input accepted');
    }
  } finally {
    for (const name of names) await root.removeEntry(name);
  }
}
self.onmessage = async ({ data }) => {
  try { await verify(data); self.postMessage('passed'); }
  catch (error) { self.postMessage(String(error)); }
};
