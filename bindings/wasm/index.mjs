import { Kind, loadWink } from './wink.mjs';
export { Codec, WinkError } from './wink.mjs';

function leaf(name) {
  if (typeof name !== 'string' || !name || name === '.' || name === '..' ||
      /[\\/\0\uD800-\uDFFF]/u.test(name)) throw TypeError('Expected an OPFS root filename');
  return name;
}

export class TransferPacket {
  constructor(name) {
    this.name = leaf(name);
    Object.freeze(this);
  }
  static open(name) { return new TransferPacket(name); }
}

export const Media = Object.freeze({
  raw: input => ({ kind: 'raw', input: leaf(input) }),
  png: input => ({ kind: 'png', input: leaf(input) }),
  jpeg: input => ({ kind: 'jpeg', input: leaf(input) }),
  heic: input => ({ kind: 'heic', input: leaf(input) }),
  webp: input => ({ kind: 'webp', input: leaf(input) }),
  wav: input => ({ kind: 'wav', input: leaf(input) }),
  mov: input => ({ kind: 'mov', input: leaf(input) }),
  audio: input => ({ kind: 'audio', input: leaf(input) }),
  video: (input, audio) => ({
    kind: 'video', input: leaf(input), ...(audio === undefined ? {} : { audio: leaf(audio) })
  }),
});

const kinds = Object.freeze({
  raw: Kind.RAW, png: Kind.PNG, audio: Kind.AUDIO, video: Kind.VIDEO,
  jpeg: Kind.JPEG, heic: Kind.HEIC, webp: Kind.WEBP, wav: Kind.WAV, mov: Kind.MOV,
});

async function prepareJpeg(file, kind, quality) {
  if (typeof createImageBitmap !== 'function' || typeof OffscreenCanvas !== 'function')
    throw Error('This browser lacks worker image decoding or OffscreenCanvas');
  const source = file.slice(0, file.size, 'image/' + kind);
  const image = await createImageBitmap(source).catch(cause => {
    throw Error(`Cannot decode ${kind}. Check the image and browser format support.`, {cause});
  });
  try {
    const {width, height} = image;
    const canvas = new OffscreenCanvas(width, height);
    const ctx = canvas.getContext('2d', {willReadFrequently: true});
    if (!ctx || !canvas.convertToBlob) throw Error('Worker canvas encoding is unavailable');
    ctx.drawImage(image, 0, 0);
    for (let y = 0; y < height; y += 64) {
      const row = ctx.getImageData(0, y, width, Math.min(64, height - y)).data;
      for (let i = 3; i < row.length; i += 4)
        if (row[i] !== 255) throw Error('JPEG conversion requires an opaque image');
    }
    const jpeg = await canvas.convertToBlob({type: 'image/jpeg', quality});
    if (jpeg.type !== 'image/jpeg') throw Error('This browser cannot encode JPEG');
    return jpeg;
  } finally { image.close(); }
}

export async function loadWinkTransfer(url) {
  const response = await fetch(url);
  if (!response.ok) throw Error(`Could not load Wink Transfer (HTTP ${response.status})`);
  const core = await loadWink(response);
  return Object.freeze({
    async compress({kind, input, audio, codec, receiver}, options = {}) {
      if (!options || typeof options !== 'object' || Array.isArray(options) || ArrayBuffer.isView(options)
          || options instanceof ArrayBuffer || Object.keys(options).some(key => key !== 'codec' && key !== 'receiver'))
        throw TypeError('Expected codec and receiver options');
      const {codec: selection = codec, receiver: capabilities = receiver} = options;
      if (typeof kind !== 'string' || !Object.hasOwn(kinds, kind)) throw TypeError('Invalid media kind');
      const name = await core.compress({
        kind: kinds[kind], input: leaf(input), audio: audio === undefined ? undefined : leaf(audio),
        codec: selection, receiver: capabilities,
      });
      return TransferPacket.open(name);
    },
    async compressAsJpeg({kind, input, audio}, {quality} = {}) {
      if (!['jpeg', 'heic', 'webp'].includes(kind) || audio !== undefined)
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
        return TransferPacket.open(await core.compress({kind: Kind.JPEG, input: temp}));
      } finally { await root.removeEntry(temp); }
    },
    async restore(packet) {
      if (!(packet instanceof TransferPacket)) throw TypeError('Expected a TransferPacket');
      const {kind, main, audio} = await core.decompress(leaf(packet.name));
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
