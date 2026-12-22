// wasm32 C ABI. Each result is copied before Rust releases its allocation.
export const Kind = Object.freeze({ RAW: 0, PNG: 1, AUDIO: 2, VIDEO: 3, JPEG: 4, HEIC: 5, WEBP: 6, WAV: 7, MOV: 8 });
export const Codec = Object.freeze({
  DEFAULT: 'default', UNCOMPRESSED: 'uncompressed', WEBP_LOSSLESS: 'webpLossless',
  DELTA_BROTLI6: 'deltaBrotli6', BROTLI9: 'brotli9',
  PNG_EXACT: 'pngExact', DELTA_PCM: 'deltaPcm',
});
const selectors = new Map([
  [Codec.DEFAULT, 0], [Codec.UNCOMPRESSED, 1], [Codec.WEBP_LOSSLESS, 2],
  [Codec.DELTA_BROTLI6, 3], [Codec.BROTLI9, 4],
  [Codec.PNG_EXACT, 5], [Codec.DELTA_PCM, 6],
]);
const errors = [null, 'invalid', 'limit', 'unsupported', 'buffer', 'internal', 'io',
  'exists', 'codecUnavailable', 'noGain'];
export class WinkError extends Error {
  constructor(code, options) {
    super(`Wink error ${code}`, options);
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
  #encoder(kind, codec = Codec.DEFAULT, receiver, streaming = false) {
    if (!Number.isInteger(kind) || kind < 0 || kind > Kind.MOV) throw RangeError('Invalid kind');
    if (!streaming && codec === Codec.DEFAULT && receiver === undefined) return this.e.wt_pack.bind(this.e, kind);
    const selector = selectors.get(codec);
    if (selector === undefined) throw TypeError('Invalid codec');
    let mask = 63;
    if (receiver !== undefined) {
      if (!Array.isArray(receiver)) throw TypeError('Expected receiver codec list');
      mask = 0;
      for (const name of receiver) {
        const id = selectors.get(name);
        if (!id) throw TypeError('Invalid receiver codec');
        mask |= 1 << (id - 1);
      }
    }
    if (streaming) mask &= 15; // WNKT2 blocks exclude whole-file PNG and PCM codecs.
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
  decompress(input, maxOutputBytes) {
    if (typeof input === 'string') return this.decompressPath(input, maxOutputBytes);
    return this.unpack(input);
  }
  async compressPath(kind, input, audio, codec, receiver) {
    if (receiver !== undefined) {
      if (!Array.isArray(receiver)) throw TypeError('Expected receiver codec list');
      receiver = [...receiver];
    }
    const encode = this.#encoder(kind, codec, receiver);
    if (kind !== Kind.VIDEO && audio !== undefined) throw TypeError('Only video accepts an audio path');
    return this.paths(async (root, held, allocations, created) => {
      const a = await this.openInput(root, input, held);
      const b = audio === undefined ? null : await this.openInput(root, audio, held);
      const total = a.getSize() + (b?.getSize() ?? 0);
      if (!Number.isSafeInteger(total)) throw new WinkError('limit');
      if (total > MAX_PAYLOAD_BYTES) {
        // Whole-file transforms cannot operate on independently framed WNKT2 blocks.
        if (codec === Codec.PNG_EXACT || codec === Codec.DELTA_PCM)
          throw new WinkError('codecUnavailable');
        if (!b && kind !== blockKind(kind) && codec !== undefined &&
            codec !== Codec.DEFAULT && codec !== Codec.UNCOMPRESSED) throw new WinkError('codecUnavailable');
        const mainCodec = kind === blockKind(kind) ? codec : Codec.UNCOMPRESSED;
        const main = b ? this.#encoder(Kind.RAW, Codec.UNCOMPRESSED) : this.#encoder(blockKind(kind), mainCodec, receiver, true);
        const side = b && this.#encoder(Kind.AUDIO, codec, receiver, true);
        return withOutput(root, created, output => writeStream(output, kind, a, b,
          bytes => this.#packBytes(main, bytes), bytes => this.#packBytes(side, bytes)));
      }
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
  async decompressPath(input, maxOutputBytes = Infinity) {
    return this.paths(async (root, held, allocations, created) => {
      const h = await this.openInput(root, input, held);
      if (h.getSize() >= 5) {
        const prefix = readAt(h, 0, 5);
        if (viewOf(prefix).getUint32(0, true) === MAGIC && prefix[4] === 2)
          return restoreStream(root, created, h, packet => this.unpack(packet), maxOutputBytes);
      }
      if (h.getSize() > MAX_PAYLOAD_BYTES + 36) throw RangeError('Packet too large');
      if (h.getSize() >= 36) {
        const header = viewOf(readAt(h, 0, 36));
        if (header.getUint32(0, true) === MAGIC && header.getUint8(4) === 1 &&
            header.getUint32(20, true) + header.getUint32(24, true) > maxOutputBytes) throw new WinkError('limit');
      }
      const [p, n] = this.readHandle(h, allocations);
      const out = this.alloc(20); allocations.push([out, 20]);
      new Uint8Array(this.e.memory.buffer, out, 20).fill(0);
      try {
        check(this.e.wt_unpack(p, n, out, out + 4, out + 12));
        const result = new DataView(this.e.memory.buffer, out, 20);
        // A re-encoded PNG can be larger than the original size in the header.
        if (result.getUint32(8, true) + result.getUint32(16, true) > maxOutputBytes) throw new WinkError('limit');
        const kind = result.getUint32(0, true);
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
    leaf(name);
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

// WNKT2 framing for large OPFS files. Rust still encodes and verifies each WNKT1 block.
const BLOCK = 4 * 1024 * 1024;
const MAGIC = 0x544b4e57;
const viewOf = bytes => new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
const blockKind = kind => kind === Kind.PNG || kind === Kind.VIDEO ? Kind.RAW : kind;

function crc32(bytes, previous = 0) {
  let crc = ~previous;
  for (const byte of bytes) {
    crc ^= byte;
    for (let bit = 0; bit < 8; bit++) crc = (crc >>> 1) ^ ((crc & 1) ? 0xedb88320 : 0);
  }
  return ~crc >>> 0;
}

function transferAt(handle, method, bytes, at) {
  for (let offset = 0; offset < bytes.length;) {
    const count = handle[method](bytes.subarray(offset), {at: at + offset});
    if (!count) throw new WinkError('io');
    offset += count;
  }
}
function readAt(file, at, length) {
  const bytes = new Uint8Array(length);
  transferAt(file, 'read', bytes, at);
  return bytes;
}

async function withOutput(root, created, run) {
  const name = `wink-${crypto.randomUUID()}`;
  return navigator.locks.request(`wink-output:${name}`, async () => {
    try { await root.getFileHandle(name); throw new WinkError('exists'); }
    catch (error) { if (error.name !== 'NotFoundError') throw error; }
    const file = await root.getFileHandle(name, {create: true});
    created.push(name);
    const handle = await file.createSyncAccessHandle();
    try {
      await run(handle);
      handle.flush();
    } finally { handle.close(); }
    return name;
  });
}

function writeStream(file, kind, main, audio, encodeMain, encodeAudio) {
  const header = new Uint8Array(32);
  const fields = viewOf(header);
  fields.setUint32(0, MAGIC, true);
  header[4] = 2;
  fields.setUint32(8, kind, true);
  fields.setBigUint64(12, BigInt(main.getSize()), true);
  fields.setBigUint64(20, BigInt(audio?.getSize() ?? 0), true);
  fields.setUint32(28, crc32(header.subarray(0, 28)), true);
  transferAt(file, 'write', header, 0);
  let crc = crc32(header), position = header.length;
  function track(source, encode) {
    const length = source.getSize();
    for (let at = 0; at < length; at += BLOCK) {
      const packet = encode(readAt(source, at, Math.min(BLOCK, length - at)));
      crc = crc32(packet.subarray(0, 36), crc);
      if (!Number.isSafeInteger(position + packet.length + 4)) throw new WinkError('limit');
      transferAt(file, 'write', packet, position);
      position += packet.length;
    }
  }
  track(main, encodeMain);
  if (audio) track(audio, encodeAudio);
  const trailer = new Uint8Array(4);
  viewOf(trailer).setUint32(0, crc, true);
  transferAt(file, 'write', trailer, position);
}

function requireValid(condition) {
  if (!condition) throw new WinkError('invalid');
}

async function restoreStream(root, created, source, decode, maxOutputBytes) {
  const size = source.getSize();
  requireValid(Number.isSafeInteger(size) && size >= 36);
  const header = readAt(source, 0, 32);
  const fields = viewOf(header);
  const kind = fields.getUint32(8, true);
  const mainSize = Number(fields.getBigUint64(12, true));
  const audioSize = Number(fields.getBigUint64(20, true));
  requireValid(fields.getUint32(0, true) === MAGIC && fields.getUint32(4, true) === 2 &&
    fields.getUint32(28, true) === crc32(header.subarray(0, 28)) &&
    kind <= Kind.MOV && mainSize > 0 && (!audioSize || kind === Kind.VIDEO) &&
    Number.isSafeInteger(mainSize + audioSize) && mainSize + audioSize > MAX_PAYLOAD_BYTES);
  // Each block below must restore to exactly its share of this total.
  if (mainSize + audioSize > maxOutputBytes) throw new WinkError('limit');

  // The exclusive OPFS handle keeps the packet stable between the two passes.
  // Check all framing and the trailer before decoding or creating any output.
  let position = 32, crc = crc32(header);
  function track(length, expected, output) {
    for (let at = 0; at < length; at += BLOCK) {
      requireValid(position <= size - 40);
      const inner = readAt(source, position, 36);
      const view = viewOf(inner);
      const encoded = view.getUint32(12, true);
      const original = Math.min(BLOCK, length - at);
      requireValid(view.getUint32(0, true) === MAGIC && inner[4] === 1 &&
        view.getUint16(6, true) === 0 && view.getUint32(8, true) === expected &&
        view.getUint32(16, true) === 0 && view.getUint32(20, true) === original &&
        view.getUint32(24, true) === 0 && view.getUint32(28, true) === 0 &&
        encoded > 0 && encoded <= size - position - 40 &&
        (inner[5] === 0 ? encoded === original :
          inner[5] === 3 && (expected !== Kind.RAW || kind === Kind.RAW) && encoded < original));
      if (output) {
        const result = decode(readAt(source, position, 36 + encoded));
        requireValid(result.main.length === original && result.kind === expected && !result.audio.length);
        transferAt(output, 'write', result.main, at);
      } else {
        crc = crc32(inner, crc);
      }
      position += 36 + encoded;
    }
  }
  track(mainSize, blockKind(kind));
  track(audioSize, Kind.AUDIO);
  requireValid(position === size - 4 && viewOf(readAt(source, position, 4)).getUint32(0, true) === crc);
  position = 32;
  const main = await withOutput(root, created, output => track(mainSize, blockKind(kind), output));
  const audio = audioSize ? await withOutput(root, created, output => track(audioSize, Kind.AUDIO, output)) : undefined;
  return {kind, main, audio};
}

// File-only adapter for the package entry point.
export const MediaKind = Object.freeze({
  RAW: 'raw', PNG: 'png', JPEG: 'jpeg', HEIC: 'heic', WEBP: 'webp',
  WAV: 'wav', MOV: 'mov', AUDIO: 'audio', VIDEO: 'video',
});

export function leaf(name) {
  if (typeof name !== 'string' || !name || name === '.' || name === '..' ||
      /[\\/\0\uD800-\uDFFF]/u.test(name)) throw TypeError('Expected an OPFS root filename');
  return name;
}

const kinds = new Map(Object.entries(MediaKind).map(([key, kind]) => [kind, Kind[key]]));

const audioBitrate = 128000;
const videoBitrate = 900000;

async function jpegAvailable() {
  try {
    if (typeof createImageBitmap !== 'function') return false;
    const canvas = new OffscreenCanvas(2, 2);
    if (!canvas.getContext('2d')) return false;
    const blob = await canvas.convertToBlob({type: 'image/jpeg'});
    return blob.type === 'image/jpeg';
  } catch { return false; }
}

async function supports(encoder, config) {
  try { return (await encoder.isConfigSupported(config)).supported === true; }
  catch { return false; }
}

// Representative configurations only. Check the actual source before converting.
export async function capabilities() {
  const video = {width: 640, height: 360, framerate: 30, bitrate: videoBitrate};
  const [jpeg, aac, h264, hevc] = await Promise.all([
    jpegAvailable(),
    supports(globalThis.AudioEncoder, {
      codec: 'mp4a.40.2', sampleRate: 48000, numberOfChannels: 2, bitrate: audioBitrate,
    }),
    supports(globalThis.VideoEncoder, {...video, codec: 'avc1.42001f'}),
    supports(globalThis.VideoEncoder, {...video, codec: 'hvc1.1.6.L93.B0'}),
  ]);
  return Object.freeze({jpeg, aac, h264, hevc});
}

async function prepareJpeg(file, kind, quality) {
  if (typeof createImageBitmap !== 'function' || typeof OffscreenCanvas !== 'function')
    throw new WinkError('codecUnavailable');
  const source = file.slice(0, file.size, 'image/' + kind);
  const image = await createImageBitmap(source).catch(cause => {
    throw new WinkError('codecUnavailable', {cause});
  });
  try {
    const {width, height} = image;
    const canvas = new OffscreenCanvas(width, height);
    const ctx = canvas.getContext('2d', {willReadFrequently: true});
    if (!ctx || !canvas.convertToBlob) throw new WinkError('codecUnavailable');
    ctx.drawImage(image, 0, 0);
    for (let y = 0; y < height; y += 64) {
      const row = ctx.getImageData(0, y, width, Math.min(64, height - y)).data;
      for (let i = 3; i < row.length; i += 4)
        if (row[i] !== 255) throw Error('JPEG conversion requires an opaque image');
    }
    const jpeg = await canvas.convertToBlob({type: 'image/jpeg', quality});
    if (jpeg.type !== 'image/jpeg') throw new WinkError('codecUnavailable');
    return jpeg;
  } finally { image.close(); }
}

function fileMedia(media) {
  if (!media || typeof media !== 'object') throw TypeError('Expected a media file');
  if ('codec' in media || 'receiver' in media)
    throw TypeError('Pass codec and receiver in the second argument of compress');
  return media;
}

function checkedOptions(options, names = ['codec', 'receiver']) {
  if (!options || typeof options !== 'object' || Array.isArray(options) || ArrayBuffer.isView(options)
      || options instanceof ArrayBuffer || Object.keys(options).some(key => !names.includes(key)))
    throw TypeError(`Expected ${names.join(' and ')} options`);
  return options;
}

export async function openFiles(url) {
  const response = await fetch(url);
  if (!response.ok) throw Error(`Could not load Wink Transfer (HTTP ${response.status})`);
  const core = await loadWink(response);
  return Object.freeze({
    async compressBlob(kind, blob, options = {}) {
      if (![MediaKind.RAW, MediaKind.PNG, MediaKind.AUDIO].includes(kind))
        throw TypeError('Expected raw, PNG or M4A input');
      const {codec, receiver} = checkedOptions(options);
      // Use the native getter and reader even for a File or a cross-realm Blob.
      const size = read(Blob.prototype, 'size').call(blob);
      if (!size) throw new WinkError('invalid');
      if (size > MAX_PAYLOAD_BYTES) throw new WinkError('limit');
      const input = new Uint8Array(await Blob.prototype.arrayBuffer.call(blob));
      const packet = core.compress({kind: kinds.get(kind), input, codec, receiver});
      return new Blob([packet], {type: 'application/octet-stream'});
    },
    async compress(media, options = {}) {
      const {kind, input, audio} = fileMedia(media);
      const {codec, receiver} = checkedOptions(options);
      if (!kinds.has(kind)) throw TypeError('Invalid media kind');
      const name = await core.compress({
        kind: kinds.get(kind), input: leaf(input), audio: audio === undefined ? undefined : leaf(audio),
        codec, receiver,
      });
      return name;
    },
    async compressAsJpeg(media, {quality} = {}) {
      const {kind, input, audio} = fileMedia(media);
      if (![MediaKind.JPEG, MediaKind.HEIC, MediaKind.WEBP].includes(kind) || audio !== undefined)
        throw TypeError('Expected JPEG, HEIC or WebP input');
      if (!Number.isFinite(quality) || quality < 0 || quality > 1)
        throw RangeError('JPEG quality must be a number from 0 to 1');
      const name = leaf(input);
      const root = await navigator.storage.getDirectory();
      const source = await (await root.getFileHandle(name)).getFile();
      const jpeg = await prepareJpeg(source, kind, quality);
      const temp = crypto.randomUUID() + '.jpg';
      const target = await root.getFileHandle(temp, {create: true});
      try {
        const writer = await target.createWritable();
        await jpeg.stream().pipeTo(writer);
        return await core.compress({kind: Kind.JPEG, input: temp});
      } finally { await root.removeEntry(temp); }
    },
    async transcode(media, profile) {
      const {kind, input, audio} = fileMedia(media);
      const audioOnly = profile === 'aac';
      if (kind !== (audioOnly ? MediaKind.WAV : MediaKind.MOV) || audio !== undefined)
        throw TypeError(audioOnly ? 'Expected WAV input' : 'Expected MOV input');
      const name = leaf(input);
      if (!(await capabilities())[profile]) throw new WinkError('codecUnavailable');
      const root = await navigator.storage.getDirectory();
      const source = await (await root.getFileHandle(name)).getFile();
      const temp = crypto.randomUUID() + (audioOnly ? '.m4a' : '.mp4');
      const target = await root.getFileHandle(temp, {create: true});
      try {
        await transcodeFile(source, target, profile);
        return await core.compress({kind: audioOnly ? Kind.AUDIO : Kind.VIDEO, input: temp});
      } finally { await root.removeEntry(temp); }
    },
    async restore(name, Media, options = {}) {
      const {maxOutputBytes} = checkedOptions(options, ['maxOutputBytes']);
      if (maxOutputBytes !== undefined && (!Number.isSafeInteger(maxOutputBytes) || maxOutputBytes < 0))
        throw RangeError('maxOutputBytes must be a nonnegative safe integer');
      const {kind, main, audio} = await core.decompress(leaf(name), maxOutputBytes);
      switch (kind) {
        case Kind.RAW: return Media.raw(main);
        case Kind.PNG: return Media.png(main);
        case Kind.JPEG: return Media.jpeg(main);
        case Kind.HEIC: return Media.heic(main);
        case Kind.WEBP: return Media.webp(main);
        case Kind.WAV: return Media.wav(main);
        case Kind.MOV: return Media.mov(main);
        case Kind.AUDIO: return Media.audio(main);
        case Kind.VIDEO: return Media.video(main, audio);
        default: throw TypeError('Unknown media kind');
      }
    },
  });
}

// Load the container reader and writer only for explicit audio/video conversions.
// Encoding uses the browser's WebCodecs implementation, never a bundled encoder.
async function transcodeFile(source, target, profile) {
  const {Input, BlobSource, WAVE, QTFF, MP4, Output, Mp4OutputFormat, StreamTarget, Conversion}
    = await import('./mediabunny.min.mjs');
  const audioOnly = profile === 'aac';
  const input = new Input({source: new BlobSource(source), formats: audioOnly ? [WAVE] : [QTFF, MP4]});
  let handle, output;
  try {
    const video = await input.getVideoTracks();
    const audio = await input.getAudioTracks();
    if (video.length !== (audioOnly ? 0 : 1) || audio.length > 1 || (audioOnly && !audio.length))
      throw new WinkError('unsupported');
    if (audio.length && !(await capabilities()).aac) throw new WinkError('codecUnavailable');
    handle = await target.createSyncAccessHandle();
    const stream = new WritableStream({
      write({position, data}) { transferAt(handle, 'write', data, position); },
    });
    output = new Output({
      format: new Mp4OutputFormat({fastStart: false}),
      target: new StreamTarget(stream, {chunked: true}),
    });
    const conversion = await Conversion.init({
      input, output, showWarnings: false,
      video: {codec: profile === 'hevc' ? 'hevc' : 'avc', bitrate: videoBitrate, forceTranscode: true},
      audio: {codec: 'aac', bitrate: audioBitrate, forceTranscode: true},
    });
    // Demuxers may offer a valid partial conversion. Never silently lose a track.
    if (!conversion.isValid || conversion.discardedTracks.length)
      throw new WinkError('codecUnavailable');
    await conversion.execute();
    handle.flush();
    if (!handle.getSize()) throw new WinkError('invalid');
  } catch (error) {
    if (output && output.state !== 'finalized') await output.cancel().catch(() => {});
    if (error instanceof WinkError) throw error;
    if (error.name === 'NotSupportedError' || error.name === 'EncodingError')
      throw new WinkError('codecUnavailable', {cause: error});
    throw error;
  } finally {
    handle?.close();
    input.dispose();
  }
}
