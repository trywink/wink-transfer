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
  audio: input => ({ kind: 'audio', input: leaf(input) }),
  video: (input, audio) => ({
    kind: 'video', input: leaf(input), ...(audio === undefined ? {} : { audio: leaf(audio) })
  }),
});

const kinds = Object.freeze({ raw: Kind.RAW, png: Kind.PNG, audio: Kind.AUDIO, video: Kind.VIDEO });

export async function loadWinkTransfer(url) {
  const response = await fetch(url);
  if (!response.ok) throw Error(`Could not load Wink Transfer (HTTP ${response.status})`);
  const core = await loadWink(response);
  return Object.freeze({
    async compress({kind, input, audio, codec, receiver}) {
      if (typeof kind !== 'string' || !Object.hasOwn(kinds, kind)) throw TypeError('Invalid media kind');
      const name = await core.compress({
        kind: kinds[kind], input: leaf(input), audio: audio === undefined ? undefined : leaf(audio),
        codec, receiver,
      });
      return TransferPacket.open(name);
    },
    async restore(packet) {
      if (!(packet instanceof TransferPacket)) throw TypeError('Expected a TransferPacket');
      const {kind, main, audio} = await core.decompress(leaf(packet.name));
      switch (kind) {
        case Kind.RAW: return Media.raw(main);
        case Kind.PNG: return Media.png(main);
        case Kind.AUDIO: return Media.audio(main);
        case Kind.VIDEO: return Media.video(main, audio);
        default: throw TypeError('Unknown media kind');
      }
    },
  });
}
