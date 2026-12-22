import { readFile } from 'node:fs/promises';
import assert from 'node:assert/strict';
import { Codec, Kind, WinkError, loadWink } from './internal/wink.mjs';
const wink = await loadWink(await readFile(process.argv[2]));
const input = Uint8Array.of(1,2,3,4);
const packet = wink.pack(0,input);
const decoded = wink.unpack(packet);
assert.equal(decoded.kind,0); assert.deepEqual(decoded.main,input); assert.equal(decoded.audio.length,0);
assert.throws(()=>wink.unpack(new Uint8Array()));
// Retained JS copies must survive subsequent allocations/free calls.
for(let i=0;i<50;i++) wink.pack(0,input);
assert.deepEqual(decoded.main,input);
console.log('WASM smoke passed');
const raw = new Uint8Array(4096).fill(42);
for (const codec of [Codec.DEFAULT, Codec.BROTLI9]) {
  const packed = wink.compress({kind: Kind.RAW, input: raw, codec});
  assert.equal(packed[5], 3);
  assert.equal(wink.decompress(packed).kind, Kind.RAW);
  assert.deepEqual(wink.decompress(packed).main, raw);
}
assert.equal(wink.compress({kind: Kind.RAW, input: raw, receiver: [Codec.UNCOMPRESSED]})[5], 0);
for (const kind of [1,2,3,4,5,6,7,8]) {
  const main = new Uint8Array(4096).fill(42);
  const audio = kind === 3 ? new Uint8Array(1024).fill(15) : new Uint8Array();
  const packed = wink.compress(kind, main, audio);
  assert.deepEqual(wink.compress({kind, input: main, audio: kind === 3 ? audio : undefined}), packed);
  const result = wink.decompress(packed);
  assert.equal(result.kind, kind);
  assert.deepEqual(result.main, main);
  assert.deepEqual(result.audio, audio);
  for (const n of [0,1,packed.length-1]) assert.throws(() => wink.decompress(packed.subarray(0,n)));
  const bad = packed.slice(); bad[bad.length-1] ^= 1;
  assert.throws(() => wink.decompress(bad));
}
for (const kind of [-1,9,NaN,1.5]) assert.throws(() => wink.compress(kind,input));
assert.throws(() => wink.compress(0,[]));
assert.throws(() => wink.compress(2,input,input));
assert.throws(() => wink.compress(1,new Uint8Array()));
console.log('Web API kinds and malformed inputs passed');
if (typeof SharedArrayBuffer !== "undefined")
  assert.throws(() => wink.compress(0,new Uint8Array(new SharedArrayBuffer(1))));
const exotic = new Uint8Array([5,6]);
Object.defineProperty(exotic, 'length', {get() { throw Error('untrusted length'); }});
assert.deepEqual(wink.decompress(wink.compress(0,exotic)).main, Uint8Array.of(5,6));

const first = wink.allocate(16), second = wink.allocate(8);
wink.view(second).fill(11);
try { wink.e.memory.toResizableBuffer?.(); } catch (error) {
  if (!(error instanceof TypeError || error instanceof RangeError)) throw error;
}
const old = wink.view(first);
wink.release(first);
assert.equal(old.byteLength, 0);
assert.throws(() => wink.view(first));
assert.deepEqual(wink.view(second), new Uint8Array(8).fill(11));
wink.release(second);

const hasCode = code => e => e instanceof WinkError && e.code === code;
// Mono PCM16 at 16 kHz, with 8192 little-endian samples.
const ramp = new Uint8Array(44 + 16384);
ramp.set(Buffer.from('UklGRiRAAABXQVZFZm10IBAAAAABAAEAgD4AAAB9AAACABAAZGF0YQBAAAA=', 'base64'));
const samples = new DataView(ramp.buffer, 44);
for (let i = 0; i < 8192; ++i) samples.setInt16(i * 2, i * 3, true);
const pcm = {kind: Kind.WAV, input: ramp, codec: Codec.DELTA_PCM};
const delta = wink.compress({...pcm, receiver: [Codec.DELTA_PCM]});
assert.equal(delta[5], 5);
assert.deepEqual(wink.decompress(delta).main, ramp);
assert.throws(() => wink.compress({...pcm, receiver: [Codec.BROTLI9]}), hasCode('codecUnavailable'));
assert.throws(() => wink.compress({...pcm, codec: Codec.PNG_EXACT}), hasCode('codecUnavailable'));
assert.notEqual(wink.compress({kind: Kind.WAV, input: ramp, receiver: [Codec.UNCOMPRESSED, Codec.BROTLI9]})[5], 5);

const voice = new Uint8Array(4096).fill(42);
const audio = {kind: Kind.AUDIO, input: voice};
const explicit = {...audio, codec: Codec.BROTLI9};
const original = wink.compress({...audio, codec: Codec.UNCOMPRESSED});
assert.equal(original[5], 0);
assert.deepEqual(wink.decompress(original).main, voice);
assert.deepEqual(wink.compress({...audio, receiver: [Codec.UNCOMPRESSED]}), original);
const compressed = wink.compress({...explicit, receiver: [Codec.BROTLI9]});
assert.equal(compressed[5], 3);
assert.deepEqual(compressed, wink.pack(Kind.AUDIO, voice));
assert.deepEqual(compressed, wink.compress({...audio, codec: Codec.DEFAULT, receiver: [Codec.UNCOMPRESSED, Codec.BROTLI9]}));
assert.throws(() => wink.compress({...explicit, receiver: [Codec.UNCOMPRESSED]}), hasCode('codecUnavailable'));
assert.throws(() => wink.compress({...audio, receiver: []}), hasCode('codecUnavailable'));
assert.throws(() => wink.compress({...audio, codec: Codec.WEBP_LOSSLESS}), hasCode('codecUnavailable'));
assert.throws(() => wink.compress({...explicit, kind: Kind.VIDEO}), hasCode('codecUnavailable'));
assert.throws(() => wink.compress({...explicit, input}), hasCode('noGain'));
assert.throws(() => wink.compress({...audio, input, receiver: [Codec.BROTLI9]}), hasCode('noGain'));
assert.equal(wink.compress({...audio, input})[5], 0);
for (const codec of [null, 4, 'unknown', '__proto__'])
  assert.throws(() => wink.compress({...audio, codec}), TypeError);
for (const receiver of [15, null, Codec.UNCOMPRESSED, [Codec.DEFAULT], [Codec.BROTLI9, 'unknown']])
  assert.throws(() => wink.compress({...audio, receiver}), TypeError);

const movie = wink.allocate(input.length), sound = wink.allocate(voice.length);
try {
  wink.view(movie).set(input);
  wink.view(sound).set(voice);
  const media = {kind: Kind.VIDEO, input: movie, audio: sound, codec: Codec.BROTLI9};
  assert.throws(() => wink.compress({...media, receiver: []}), hasCode('codecUnavailable'));
  assert.throws(() => wink.compress({...media, audio: voice}), TypeError);
  const result = wink.compress(media);
  assert.deepEqual(result, wink.compress(Kind.VIDEO, input, voice));
  assert.deepEqual(wink.decompress(result), {kind: Kind.VIDEO, main: input, audio: voice});
  assert.deepEqual(wink.view(sound), voice);
} finally { wink.release(sound); wink.release(movie); }
assert.throws(() => wink.compress({...explicit, input: sound}), TypeError);
console.log('Typed codec selection, receiver limits, handles and errors passed');

// No navigator.storage or OPFS is available in this test.
import { loadWinkTransfer, MediaKind } from './index.mjs';
const wasmURL = URL.createObjectURL(new Blob([await readFile(process.argv[2])]));
try {
  const transfer = await loadWinkTransfer(wasmURL);
  const source = new Blob([raw]);
  for (const [kind, id] of [[MediaKind.RAW, Kind.RAW], [MediaKind.AUDIO, Kind.AUDIO], [MediaKind.PNG, Kind.PNG]]) {
    const blob = await transfer.compressBlob(kind, source);
    assert.ok(blob instanceof Blob);
    const bytes = new Uint8Array(await blob.arrayBuffer());
    assert.deepEqual(bytes, wink.compress(id, raw));
    assert.deepEqual(wink.decompress(bytes).main, raw);
  }
  const exact = await transfer.compressBlob(MediaKind.RAW, source, {receiver: [Codec.UNCOMPRESSED]});
  assert.equal(exact.size, source.size + 36);
  await assert.rejects(transfer.compressBlob(MediaKind.VIDEO, source), TypeError);
  await assert.rejects(transfer.compressBlob(MediaKind.RAW, raw), TypeError);
  await assert.rejects(transfer.compressBlob(MediaKind.RAW, source, {quality: 1}), TypeError);
  await assert.rejects(transfer.compressBlob(MediaKind.RAW, new Blob()), {code: 'invalid'});
  const mib = new Blob([new Uint8Array(1024 * 1024)]);
  await assert.rejects(transfer.compressBlob(MediaKind.RAW, new Blob([...Array(64).fill(mib), 'x'])), {code: 'limit'});
  console.log('Public Blob compression without OPFS passed');
} finally { URL.revokeObjectURL(wasmURL); }
