// Run in a DedicatedWorker with a fresh OPFS origin. Post {module} where
// module is the compiled WebAssembly.Module. Optional cases contain prepared
// {kind, input, audio?, codec, expected?} bytes and a reference packet.
import { Codec, Kind, WinkError, loadWink } from './internal/wink.mjs';

function equal(actual, expected) {
  if (actual.length !== expected.length || !expected.every((byte, i) => byte === actual[i]))
    throw Error('Packet or decoded track mismatch');
}
async function rejects(promise, code) {
  try { await promise; }
  catch (error) {
    if (error instanceof WinkError && error.code === code) return;
    throw error;
  }
  throw Error(`Expected ${code}`);
}

async function verify({module, cases}) {
  const api = await loadWink(module);
  const root = await navigator.storage.getDirectory();
  const files = new Set();
  const add = name => { files.add(name); return name; };
  const save = async bytes => {
    const name = add(crypto.randomUUID());
    const file = await root.getFileHandle(name, {create: true});
    const writer = await file.createWritable();
    await writer.write(bytes);
    await writer.close();
    return name;
  };
  const read = async name => {
    const file = await (await root.getFileHandle(name)).getFile();
    return new Uint8Array(await file.arrayBuffer());
  };
  const tiny = Uint8Array.of(1, 2, 3);
  const voice = new Uint8Array(4096).fill(42);
  cases ??= [
    {kind: Kind.AUDIO, input: voice, codec: Codec.BROTLI9},
    {kind: Kind.VIDEO, input: tiny, audio: voice, codec: Codec.BROTLI9},
  ];
  try {
    const short = {kind: Kind.AUDIO, input: await save(tiny)};
    await rejects(api.compress({...short, receiver: []}), 'codecUnavailable');
    await rejects(api.compress({...short, codec: Codec.BROTLI9}), 'noGain');
    for (const {kind, input, audio, codec, expected} of cases) {
      const packet = api.compress({kind, input, audio, codec});
      if (expected) equal(packet, expected);
      const paths = {kind, input: await save(input), audio: audio && await save(audio)};
      const receiver = [codec];
      const pending = api.compress({...paths, codec, receiver});
      receiver.length = 0; // A pending operation keeps its initial capabilities.
      const name = add(await pending);
      equal(await read(name), packet);
      equal(await read(add(await api.compress({...paths, receiver: [codec]}))), packet);
      const original = add(await api.compress({...paths, receiver: [Codec.UNCOMPRESSED]}));
      equal(await read(original), api.compress({kind, input, audio, codec: Codec.UNCOMPRESSED}));
      const decoded = await api.decompress(name);
      add(decoded.main);
      if (decoded.audio) add(decoded.audio);
      if (decoded.kind !== kind || !!decoded.audio !== !!audio) throw Error('Wrong decoded tracks');
      equal(await read(decoded.main), api.decompress(packet).main);
      if (audio) equal(await read(decoded.audio), audio);
      equal(await read(paths.input), input);
      if (audio) equal(await read(paths.audio), audio);
    }
  } finally {
    for (const name of files) await root.removeEntry(name);
  }
  for await (const name of root.keys()) throw Error(`Unexpected output ${name}`);
  return cases.length;
}

self.onmessage = async ({data}) => {
  try { self.postMessage({passed: await verify(data)}); }
  catch (error) { self.postMessage({error: String(error), stack: error.stack}); }
};
