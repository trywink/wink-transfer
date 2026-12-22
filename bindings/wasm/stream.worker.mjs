// Run in a dedicated module worker on a fresh test origin. Post the WASM URL.
import { WinkErrorCode, MediaKind, Codec, Media, TransferPacket, loadWinkTransfer } from './index.mjs';

async function verify(url) {
  const api = await loadWinkTransfer(url);
  const root = await navigator.storage.getDirectory();
  const names = new Set();
  const add = name => { names.add(name); return name; };
  const file = async name => (await root.getFileHandle(name)).getFile();
  const block = new Uint8Array(4194304).fill(42);
  async function create(length) {
    const name = add(crypto.randomUUID());
    const handle = await (await root.getFileHandle(name, {create: true})).createSyncAccessHandle();
    try {
      for (let at = 0; at < length; at += block.length)
        handle.write(block.subarray(0, length - at), {at});
    } finally { handle.close(); }
    return name;
  }
  async function check(name, length) {
    const restored = await file(add(name));
    if (restored.size !== length) throw Error('Wrong file length');
    for (let at = 0; at < length; at += block.length) {
      const bytes = new Uint8Array(await restored.slice(at, at + block.length).arrayBuffer());
      if (bytes.some(byte => byte !== 42)) throw Error('Incorrect file contents');
    }
  }
  async function reject(operation, code) {
    try { await operation(); }
    catch (error) {
      if (error.code !== code) throw error;
      for await (const name of root.keys()) if (!names.has(name)) throw Error('Leaked output');
      return;
    }
    throw Error('Expected failure');
  }
  try {
    const length = 67108865;
    const source = await create(length);
    await reject(() => api.compress(Media.wav(source), {codec: Codec.DELTA_PCM}), WinkErrorCode.CODEC_UNAVAILABLE);
    await reject(() => api.compress(Media.wav(source), {receiver: [Codec.DELTA_PCM]}), WinkErrorCode.CODEC_UNAVAILABLE);
    const packet = await api.compress(Media.wav(source));
    const packed = await file(add(packet.name));
    if (packed.size > 65536) throw Error('Expected small encoded packet');
    const data = new Uint8Array(await packed.arrayBuffer());
    if (data[4] !== 2) throw Error('Expected WNKT2');
    const digest = new Uint8Array(await crypto.subtle.digest('SHA-256', data));
    const sha256 = Array.from(digest, byte => byte.toString(16).padStart(2, '0')).join('');
    const restored = await api.restore(packet);
    if (restored.kind !== MediaKind.WAV) throw Error('Wrong kind');
    await check(restored.input, length);
    const bad = add(crypto.randomUUID());
    const target = await root.getFileHandle(bad, {create: true});
    for (const index of [5, 40, 44, 48, 52, 68, data.length - 1, data.length]) {
      const corrupt = new Uint8Array(Math.max(data.length, index + 1));
      corrupt.set(data);
      corrupt[index] ^= 1;
      const writer = await target.createWritable();
      await writer.write(corrupt);
      await writer.close();
      await reject(() => api.restore(TransferPacket.open(bad)), WinkErrorCode.INVALID);
    }
    await reject(() => api.compress(Media.wav(source), {codec: Codec.BROTLI9}), WinkErrorCode.NO_GAIN);
    const audio = await create(4096);
    const raw = await api.compress(Media.raw(source));
    if ((await file(add(raw.name))).size >= length) throw Error('Expected compressed raw blocks');
    const decoded = await api.restore(raw);
    if (decoded.kind !== MediaKind.RAW) throw Error('Wrong raw kind');
    await check(decoded.input, length);
    const resized = await (await root.getFileHandle(source)).createSyncAccessHandle();
    try { resized.truncate(length - 1); } finally { resized.close(); }
    const boundary = await api.compress(Media.raw(source));
    const exact = await file(add(boundary.name));
    const [version, codec] = new Uint8Array(await exact.slice(4, 6).arrayBuffer());
    if (exact.size >= length - 1 || version !== 1 || codec !== 3)
      throw Error('Expected WNKT1 at 64 MiB');
    await root.removeEntry(boundary.name);
    names.delete(boundary.name);
    const movie = await api.compress(Media.video(source, audio), {codec: Codec.BROTLI9, receiver: [Codec.BROTLI9]});
    add(movie.name);
    const tracks = await api.restore(movie);
    if (tracks.kind !== MediaKind.VIDEO) throw Error('Wrong track kind');
    await check(tracks.input, length - 1);
    await check(tracks.audio, 4096);
    await verifyLimit({api, root, add, reject});
    return {sha256, size: data.length};
  } finally {
    for (const name of names) await root.removeEntry(name);
  }
}
const decode = text => Uint8Array.from(atob(text), char => char.charCodeAt(0));

async function verifyLimit({api, root, add, reject}) {
  async function save(...parts) {
    const name = add(crypto.randomUUID());
    const writer = await (await root.getFileHandle(name, {create: true})).createWritable();
    await writer.write(new Blob(parts));
    await writer.close();
    return TransferPacket.open(name);
  }
  // Count created files, since a failure also removes what it had created.
  const open = FileSystemDirectoryHandle.prototype.getFileHandle;
  let created = 0;
  FileSystemDirectoryHandle.prototype.getFileHandle = function (name, options) {
    if (options?.create) created++;
    return open.call(this, name, options);
  };
  async function refuse(packet, maxOutputBytes, code, files = 0) {
    created = 0;
    await reject(() => api.restore(packet, {maxOutputBytes}), code);
    if (created !== files) throw Error(`Created ${created} files instead of ${files}`);
  }
  async function accept(packet, maxOutputBytes) {
    const {input} = await api.restore(packet, {maxOutputBytes});
    if ((await (await root.getFileHandle(add(input))).getFile()).size !== maxOutputBytes)
      throw Error('Wrong restored length');
  }
  try {
    // 1,036 bytes that restore 80 MiB of zeros: header, 20 times the same block, trailer.
    const block = decode('V05LVAEDAAAAAAAADgAAAAAAAAAAAEAAAAAAAAAAAADFXIcfm///PwAkAOKxQHLvfwA=');
    const small = await save(decode('V05LVAIAAAAAAAAAAAAABQAAAAAAAAAAAAAAAGUcFpE='), ...Array(20).fill(block), decode('2eiUVQ=='));
    for (const limit of [0, 67108864, 83886079]) await refuse(small, limit, WinkErrorCode.LIMIT);
    await accept(small, 83886080);

    // The last block declares 100 bytes and expands to 4 MiB.
    const liar = await save(decode('V05LVAIAAAAAAAAAZAAABAAAAAAAAAAAAAAAAOAE8KE='), ...Array(16).fill(block),
      decode('V05LVAEDAAAAAAAADgAAAAAAAABkAAAAAAAAAAAAAAA858BYm///PwAkAOKxQHLvfwA='), decode('uuIKUQ=='));
    await refuse(liar, 67108964, WinkErrorCode.INVALID, 1);

    // The header of this PNG packet says 92 bytes. The restored file has 143.
    const png = await save(decode('V05LVAEBAAABAAAAWwAAAAAAAABcAAAAAAAAAAAAAABvTXSqV1BJMQgAAAAIAAAAA1JJRkZGAAAAV0VCUFZQOEw5AAAALwfAAQDNVSAiAh6IBAAAAACAAQAAAGAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEABERJ4GAA=='));
    for (const limit of [91, 142]) await refuse(png, limit, WinkErrorCode.LIMIT);
    await accept(png, 143);

    for (const options of [{maxOutputBytes: -1}, {maxOutputBytes: NaN}, {maxOutputBytes: 1.5},
                           {maxOutputBytes: '1'}, {maxOutput: 1}, 1]) {
      try { await api.restore(png, options); }
      catch (error) { if (error instanceof RangeError || error instanceof TypeError) continue; throw error; }
      throw Error('Invalid output limit accepted');
    }
  } finally { FileSystemDirectoryHandle.prototype.getFileHandle = open; }
}
self.onmessage = async ({data}) => {
  try { self.postMessage(await verify(data)); }
  catch (error) { self.postMessage({error: String(error), stack: error.stack}); }
};
