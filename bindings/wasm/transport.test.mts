// Compile with tsc --strict --noEmit --module nodenext --lib es2022,dom
import { Codec, Kind, WinkError, type Media, type OwnedBytes, type ReceiverCodec, type Wink } from './internal/wink.mjs';
export function webTransport(api: Wink, socket: WebSocket, video: Uint8Array, voice: Uint8Array) {
  const packet = api.compress({kind: Kind.VIDEO, input: video, audio: voice});
  const decoded = api.decompress(packet);
  socket.send(packet);
  return [new Blob([packet]), new Response(decoded.main), new Blob([decoded.audio])];
}
export function selections(api: Wink, bytes: Uint8Array, kind: 0 | 1 | 2) {
  const receiver: readonly ReceiverCodec[] = [Codec.UNCOMPRESSED, Codec.BROTLI9];
  const legacy: Media<Uint8Array> = {kind, input: bytes};
  const raw: OwnedBytes = api.compress(legacy);
  const image: OwnedBytes = api.compress({kind: Kind.PNG, input: bytes, codec: Codec.WEBP_LOSSLESS});
  const file: Promise<string> = api.compress({kind: Kind.PNG, input: 'image', codec: Codec.DELTA_BROTLI6});
  const movie: Promise<string> = api.compress({kind: Kind.VIDEO, input: 'movie', audio: 'voice', codec: Codec.BROTLI9, receiver});
  const handle = api.allocate(bytes.length);
  try {
    api.view(handle).set(bytes);
    const sound: OwnedBytes = api.compress({kind: Kind.AUDIO, input: handle, codec: Codec.DEFAULT, receiver});
    return {raw, image, file, movie, sound};
  } catch (e) {
    if (e instanceof WinkError && (e.code === 'codecUnavailable' || e.code === 'noGain')) return undefined;
    throw e;
  } finally { api.release(handle); }
}
function typeErrors(api: Wink, video: Uint8Array, voice: Uint8Array) {
  // @ts-expect-error only video has an additional track
  api.compress({kind: Kind.PNG, input: video, audio: voice});
  // @ts-expect-error path and memory inputs cannot be mixed
  api.compress({kind: Kind.VIDEO, input: "video", audio: voice});
  // @ts-expect-error raw bytes cannot use a PNG transform
  api.compress({kind: Kind.RAW, input: video, codec: Codec.WEBP_LOSSLESS});
  // @ts-expect-error PNG cannot use the audio codec
  api.compress({kind: Kind.PNG, input: video, codec: Codec.BROTLI9});
  // @ts-expect-error audio cannot use the PNG transform
  api.compress({kind: Kind.AUDIO, input: "voice", codec: Codec.DELTA_BROTLI6});
  // @ts-expect-error Brotli on video requires a separate audio track
  api.compress({kind: Kind.VIDEO, input: video, codec: Codec.BROTLI9});
  // @ts-expect-error receiver capabilities are concrete codecs
  api.compress({kind: Kind.AUDIO, input: voice, receiver: [Codec.DEFAULT]});
  // @ts-expect-error numeric masks are internal
  api.compress({kind: Kind.AUDIO, input: voice, receiver: 15});
  // @ts-expect-error numeric selectors are internal
  api.compress({kind: Kind.AUDIO, input: voice, codec: 4});
  // @ts-expect-error handles and external arrays cannot be mixed
  api.compress({kind: Kind.VIDEO, input: api.allocate(1), audio: voice, codec: Codec.BROTLI9});
}
