import { MediaKind, capabilities, leaf, openFiles } from './internal/wink.mjs';
export { Codec, WinkError, MediaKind } from './internal/wink.mjs';

export const WinkErrorCode = Object.freeze({
  INVALID: 'invalid', LIMIT: 'limit', UNSUPPORTED: 'unsupported', BUFFER: 'buffer',
  INTERNAL: 'internal', IO: 'io', EXISTS: 'exists', CODEC_UNAVAILABLE: 'codecUnavailable',
  NO_GAIN: 'noGain', UNKNOWN: 'unknown',
});

export class TransferPacket {
  constructor(name) {
    this.name = leaf(name);
    Object.freeze(this);
  }
  static open(name) { return new TransferPacket(name); }
}

export const Media = Object.freeze({
  raw: input => ({ kind: MediaKind.RAW, input: leaf(input) }),
  png: input => ({ kind: MediaKind.PNG, input: leaf(input) }),
  jpeg: input => ({ kind: MediaKind.JPEG, input: leaf(input) }),
  heic: input => ({ kind: MediaKind.HEIC, input: leaf(input) }),
  webp: input => ({ kind: MediaKind.WEBP, input: leaf(input) }),
  wav: input => ({ kind: MediaKind.WAV, input: leaf(input) }),
  mov: input => ({ kind: MediaKind.MOV, input: leaf(input) }),
  audio: input => ({ kind: MediaKind.AUDIO, input: leaf(input) }),
  video: (input, audio) => ({
    kind: MediaKind.VIDEO, input: leaf(input), ...(audio === undefined ? {} : { audio: leaf(audio) })
  }),
});

export async function loadWinkTransfer(url) {
  const files = await openFiles(url);
  return Object.freeze({
    capabilities,
    compressBlob: files.compressBlob,
    async compress(media, options) {
      return TransferPacket.open(await files.compress(media, options));
    },
    async compressAsJpeg(media, options) {
      return TransferPacket.open(await files.compressAsJpeg(media, options));
    },
    async compressAsAac(media) {
      return TransferPacket.open(await files.transcode(media, 'aac'));
    },
    async compressAsH264(media) {
      return TransferPacket.open(await files.transcode(media, 'h264'));
    },
    async compressAsHevc(media) {
      return TransferPacket.open(await files.transcode(media, 'hevc'));
    },
    async restore(packet, options) {
      if (!(packet instanceof TransferPacket)) throw TypeError('Expected a TransferPacket');
      return files.restore(packet.name, Media, options);
    },
  });
}
