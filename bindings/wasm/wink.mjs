// wasm32 C ABI. Each result is copied before Rust releases its allocation.
export const Kind = Object.freeze({ RAW: 0, PNG: 1, AUDIO: 2, VIDEO: 3, JPEG: 4, HEIC: 5, WEBP: 6, WAV: 7, MOV: 8 });
export const Codec = Object.freeze({
  AUTO: 'auto', ORIGINAL: 'original', WEBP_LOSSLESS: 'webpLossless',
  DELTA_BROTLI6: 'deltaBrotli6', BROTLI9: 'brotli9',
});
const selectors = new Map([
  [Codec.AUTO, 0], [Codec.ORIGINAL, 1], [Codec.WEBP_LOSSLESS, 2],
  [Codec.DELTA_BROTLI6, 3], [Codec.BROTLI9, 4],
]);
const errors = [null, 'invalid', 'limit', 'unsupported', 'buffer', 'internal', 'io',
  'exists', 'codecUnavailable', 'noGain'];
export class WinkError extends Error {
  constructor(code) {
    super(`Wink error ${code}`);
    this.name = 'WinkError';
    this.code = code;
  }
}
function check(status) {
  if (status) throw new WinkError(errors[status] ?? 'unknown');
}
export const MAX_PAYLOAD_BYTES = 67108864;
// Normalize views before any allocation. Do not trust overridable properties
// (including length) when freeing memory allocated in WebAssembly.
const typedArray = Object.getPrototypeOf(Uint8Array.prototype);
const read = (proto, name) => Object.getOwnPropertyDescriptor(proto, name)?.get;
const getBuffer = read(typedArray, 'buffer');
const getOffset = read(typedArray, 'byteOffset');
const getLength = read(typedArray, 'byteLength');
const getType = read(typedArray, Symbol.toStringTag);
const getResizable = read(ArrayBuffer.prototype, 'resizable');
const getSize = read(ArrayBuffer.prototype, 'byteLength');
export class Wink {
  #handles = new WeakMap();
  allocate(size) {
    if (!Number.isSafeInteger(size) || size < 0 || size > MAX_PAYLOAD_BYTES) throw RangeError('Invalid size');
    const p = this.alloc(size), token = Object.freeze({});
    this.#handles.set(token, {p, size, live: true});
    return token;
  }
  view(token) {
    const h = this.#handle(token);
    return new Uint8Array(this.e.memory.buffer, h.p, h.size);
  }
  #handle(token) {
    const h = this.#handles.get(token);
    if (!h?.live) throw TypeError('Invalid or released handle');
    return h;
  }
  release(token) {
    const h = this.#handles.get(token);
    if (!h) throw TypeError('Invalid handle');
    if (!h.live) return;
    // Detach every previously issued view before recycling the allocation.
    this.e.memory.toFixedLengthBuffer?.();
    this.e.memory.grow(0);
    h.live = false;
    if (h.p) this.e.wt_dealloc(h.p, h.size);
  }
  // Resolve user-supplied values before borrowing handles or awaiting OPFS.
  // Rust decides which codecs apply to this media and receiver.
  #encoder(kind, codec = Codec.AUTO, receiver) {
    if (!Number.isInteger(kind) || kind < 0 || kind > Kind.MOV) throw RangeError('Invalid kind');
    if (codec === Codec.AUTO && receiver === undefined) return this.e.wt_pack.bind(this.e, kind);
    const selector = selectors.get(codec);
    if (selector === undefined) throw TypeError('Invalid codec');
    let mask = 15;
    if (receiver !== undefined) {
      if (!Array.isArray(receiver)) throw TypeError('Expected receiver codec list');
      mask = 0;
      for (const name of receiver) {
        const id = selectors.get(name);
        if (!id) throw TypeError('Invalid receiver codec');
        mask |= 1 << (id - 1);
      }
    }
    if (!this.e.wt_pack_with_codec) throw new WinkError('unsupported');
    return this.e.wt_pack_with_codec.bind(this.e, kind, selector, mask);
  }
  compress(kind, input, audio) {
    let codec, receiver;
    if (arguments.length === 1 && kind && typeof kind === 'object')
      ({kind, input, audio, codec, receiver} = kind);
    if (typeof input === 'string') return this.compressPath(kind, input, audio, codec, receiver);
    const encode = this.#encoder(kind, codec, receiver);
    if (this.#handles.has(input)) {
      const a = this.#handle(input), b = audio === undefined ? {p:0,size:0} : this.#handle(audio);
      if (a.size + b.size > MAX_PAYLOAD_BYTES) throw RangeError('Invalid payload');
      return this.#packed(encode, a.p, a.size, b.p, b.size);
    }
    return this.#packBytes(encode, input, audio);
  }
  decompress(input) {
    if (typeof input === 'string') return this.decompressPath(input);
    return this.unpack(input);
  }
  async compressPath(kind, input, audio, codec, receiver) {
    const encode = this.#encoder(kind, codec, receiver);
    if (kind !== Kind.VIDEO && audio !== undefined) throw TypeError('Only video accepts an audio path');
    return this.paths(async (root, held, allocations, created) => {
      const a = await this.openInput(root, input, held);
      const b = audio === undefined ? null : await this.openInput(root, audio, held);
      if (a.getSize() + (b?.getSize() ?? 0) > MAX_PAYLOAD_BYTES) throw RangeError('Payload too large');
      const [ap, an] = this.readHandle(a, allocations);
      const [bp, bn] = b ? this.readHandle(b, allocations) : [0, 0];
      const out = this.alloc(8); allocations.push([out, 8]);
      new Uint8Array(this.e.memory.buffer, out, 8).fill(0);
      try {
        check(encode(ap, an, bp, bn, out));
        return await this.writeResult(root, out, created);
      } finally { this.e.wt_free(out); }
    });
  }
  async decompressPath(input) {
    return this.paths(async (root, held, allocations, created) => {
      const h = await this.openInput(root, input, held);
      if (h.getSize() > MAX_PAYLOAD_BYTES + 36) throw RangeError('Packet too large');
      const [p, n] = this.readHandle(h, allocations);
      const out = this.alloc(20); allocations.push([out, 20]);
      new Uint8Array(this.e.memory.buffer, out, 20).fill(0);
      try {
        check(this.e.wt_unpack(p, n, out, out + 4, out + 12));
        const kind = new DataView(this.e.memory.buffer).getUint32(out, true);
        const main = await this.writeResult(root, out + 4, created);
        const audio = new DataView(this.e.memory.buffer).getUint32(out + 16, true)
          ? await this.writeResult(root, out + 12, created) : undefined;
        return {kind, main, audio};
      } finally { this.e.wt_free(out + 4); this.e.wt_free(out + 12); }
    });
  }
  async paths(operation) {
    if (typeof DedicatedWorkerGlobalScope === 'undefined' || !(globalThis instanceof DedicatedWorkerGlobalScope))
      throw Error('Path operations require a DedicatedWorker');
    if (this.pathBusy) throw Error('Path operation already running');
    this.pathBusy = true;
    const held = [], allocations = [], created = [];
    let root;
    try {
      root = await navigator.storage.getDirectory();
      return await operation(root, held, allocations, created);
    } catch (error) {
      if (root) for (const name of created) await root.removeEntry(name).catch(() => {});
      throw error;
    } finally {
      for (const h of held) h.close();
      for (const [p, n] of allocations) if (p) this.e.wt_dealloc(p, n);
      this.pathBusy = false;
    }
  }
  async openInput(root, name, held) {
    if (typeof name !== 'string' || !name || /[\uD800-\uDFFF]/u.test(name) || name === '.' || name === '..' || /[\\/\0]/.test(name))
      throw TypeError('Expected OPFS root leaf name');
    const file = await root.getFileHandle(name);
    const h = await file.createSyncAccessHandle();
    held.push(h);
    if (!h.getSize()) throw RangeError('Empty file');
    return h;
  }
  readHandle(h, allocations) {
    const n = h.getSize(), p = this.alloc(n); allocations.push([p, n]);
    let done = 0;
    while (done < n) {
      const count = h.read(new Uint8Array(this.e.memory.buffer, p + done, n - done), {at: done});
      if (!count) throw Error('Short OPFS read'); done += count;
    }
    return [p, n];
  }
  async writeResult(root, descriptor, created) {
    const view = new DataView(this.e.memory.buffer);
    const p = view.getUint32(descriptor, true), n = view.getUint32(descriptor + 4, true);
    const name = `wink-${crypto.randomUUID()}`;
    return navigator.locks.request(`wink-output:${name}`, async () => {
    try { await root.getFileHandle(name); throw Error('Output already exists'); }
    catch (e) { if (e.name !== 'NotFoundError') throw e; }
    const file = await root.getFileHandle(name, {create: true}); created.push(name);
    const h = await file.createSyncAccessHandle();
    try {
      let done = 0;
      while (done < n) {
        const count = h.write(new Uint8Array(this.e.memory.buffer, p + done, n - done), {at: done});
        if (!count) throw Error('Short OPFS write'); done += count;
      }
      h.truncate(n); h.flush();
    } finally { h.close(); }
    return name;
    });
  }
  constructor(instance) { this.e = instance.exports; getSize.call(this.e.memory.buffer); if (this.e.wt_version() !== 1) throw Error('Unsupported Wink ABI'); }
  alloc(n) { const p = this.e.wt_alloc(n) >>> 0; if (n && !p) throw Error('Allocation failed'); return p; }
  bytes(value) {
    if (getType.call(value) !== 'Uint8Array') throw TypeError('Expected Uint8Array');
    const buffer = getBuffer.call(value);
    getSize.call(buffer); // ArrayBuffer only, including across realms.
    if (buffer === this.e.memory.buffer || getResizable?.call(buffer)) throw TypeError('Expected stable external input');
    return new Uint8Array(buffer, getOffset.call(value), getLength.call(value));
  }
  input(value) { const p = this.alloc(value.length); new Uint8Array(this.e.memory.buffer, p, value.length).set(value); return p; }
  result(p) { const v = new DataView(this.e.memory.buffer); return new Uint8Array(this.e.memory.buffer, v.getUint32(p,true), v.getUint32(p+4,true)).slice(); }
  pack(kind, input, audio) {
    return this.#packBytes(this.#encoder(kind), input, audio);
  }
  #packBytes(encode, input, audio) {
    input = this.bytes(input);
    if (audio !== undefined) audio = this.bytes(audio);
    const n = audio?.length ?? 0;
    if (input.length + n > MAX_PAYLOAD_BYTES) throw RangeError('Payload too large');
    let a = 0, b = 0;
    try {
      a = this.input(input);
      if (n) b = this.input(audio);
      return this.#packed(encode, a, input.length, b, n);
    } finally {
      if (b) this.e.wt_dealloc(b, n);
      if (a) this.e.wt_dealloc(a, input.length);
    }
  }
  #packed(encode, a, n, b, m) {
    const out = this.alloc(8);
    new Uint8Array(this.e.memory.buffer, out, 8).fill(0);
    try {
      check(encode(a, n, b, m, out));
      return this.result(out);
    } finally { this.e.wt_free(out); this.e.wt_dealloc(out, 8); }
  }
  unpack(packet) {
    packet=this.bytes(packet); if (packet.length > MAX_PAYLOAD_BYTES + 36) throw RangeError("Packet too large"); let p=0,o=0;
    try { p=this.input(packet); o=this.alloc(20); new Uint8Array(this.e.memory.buffer,o,20).fill(0);
      check(this.e.wt_unpack(p,packet.length,o,o+4,o+12));
      return {kind:new DataView(this.e.memory.buffer).getUint32(o,true), main:this.result(o+4), audio:this.result(o+12)};
    } finally { if(o) { this.e.wt_free(o+4); this.e.wt_free(o+12); this.e.wt_dealloc(o,20); } if(p) this.e.wt_dealloc(p,packet.length); }
  }
}
export async function loadWink(source, imports = {}) {
  const bytes = typeof Response !== "undefined" && source instanceof Response ? await source.arrayBuffer() : source;
  const result = await WebAssembly.instantiate(bytes, imports);
  return new Wink(result.instance ?? result);
}
