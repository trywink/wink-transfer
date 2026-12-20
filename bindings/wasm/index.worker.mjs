import { Codec, Media, TransferPacket, loadWinkTransfer } from './index.mjs';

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
      const packet = await api.compress({...media, codec: Codec.ORIGINAL});
      const restored = await api.restore(TransferPacket.open(remember(packet.name)));
      remember(restored.input);
      if (restored.audio) remember(restored.audio);
      if (restored.kind !== media.kind || await read(restored.input) !== text ||
          !!media.audio !== !!restored.audio || (restored.audio && await read(restored.audio) !== text))
        throw Error('Round trip failed');
    }
    for (const run of [() => api.compress({kind: 'raw', input: new Uint8Array(1)}),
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
