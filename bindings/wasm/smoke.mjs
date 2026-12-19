import { readFile } from 'node:fs/promises';
import assert from 'node:assert/strict';
import { loadWink } from './wink.mjs';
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
for (const kind of [1,2,3]) {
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
for (const kind of [-1,4,NaN,1.5]) assert.throws(() => wink.compress(kind,input));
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
