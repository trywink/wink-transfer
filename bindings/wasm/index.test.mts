import { MediaKind, Codec, Media, TransferPacket, loadWinkTransfer } from './index.mjs';
const api = await loadWinkTransfer('./wink_transfer.wasm');
await api.compress(Media.raw('opaque.bin'), {codec: Codec.BROTLI9});
const packet = await api.compress(Media.png('capture.png'));
await api.compress(Media.png('capture.png'), {codec: Codec.PNG_EXACT, receiver: [Codec.PNG_EXACT]});
await api.compress(Media.wav('tone.wav'), {codec: Codec.DELTA_PCM, receiver: [Codec.DELTA_PCM]});
// @ts-expect-error Delta PCM requires WAV
await api.compress(Media.audio('voice.m4a'), {codec: Codec.DELTA_PCM});
// @ts-expect-error PNG Exact requires a PNG
await api.compress(Media.wav('tone.wav'), {codec: Codec.PNG_EXACT});
const restored: Media = await api.restore(packet);
await api.restore(TransferPacket.open(packet.name));
await api.restore(packet, {maxOutputBytes: 64 * 1024 * 1024});
// @ts-expect-error the output limit is a named option
await api.restore(packet, 64 * 1024 * 1024);
await api.compress(Media.video('a.mp4', 'b.m4a'), {codec: Codec.BROTLI9});
await api.compress(Media.png('a.png'), {receiver: [Codec.UNCOMPRESSED]});
// @ts-expect-error input must be an OPFS filename
Media.png(new Uint8Array());
// @ts-expect-error a filename is not a packet
await api.restore('packet');
// @ts-expect-error a byte array is not a packet
await api.restore(new Uint8Array());
const misplaced = {...Media.png('a.png'), codec: Codec.WEBP_LOSSLESS};
// @ts-expect-error a Media value describes files only
const invalid: Media = misplaced;
// @ts-expect-error a valid codec must still be passed separately
await api.compress(misplaced);
// @ts-expect-error a second options object cannot override misplaced options
await api.compress(misplaced, {codec: Codec.DEFAULT});
// @ts-expect-error receiver belongs in the second argument
await api.compress({...Media.wav('a.wav'), receiver: [Codec.UNCOMPRESSED]});
// @ts-expect-error JPEG preparation also requires file-only Media
await api.compressAsJpeg({...Media.webp('a.webp'), codec: Codec.DEFAULT}, {quality: 0.8});
// @ts-expect-error PNG cannot carry a separate audio track
await api.compress({...Media.png('a.png'), audio: 'b.m4a'});
// @ts-expect-error memory management stays internal
api.allocate(4);
await api.compress(Media.png('a.png'), {codec: Codec.WEBP_LOSSLESS});
await api.compress(Media.video('v.mp4', 'a.m4a'), {codec: Codec.BROTLI9});
for (const factory of [Media.jpeg, Media.heic, Media.webp, Media.wav, Media.mov]) {
  const media = factory('example');
  await api.compress(media);
  await api.compress(media, {codec: Codec.BROTLI9, receiver: [Codec.BROTLI9]});
  await api.compress(media, {codec: Codec.UNCOMPRESSED});
  // @ts-expect-error PNG transforms do not apply to exact files
  await api.compress(media, {codec: Codec.WEBP_LOSSLESS});
}
// @ts-expect-error Brotli requires separate audio for video
await api.compress(Media.video('v.mp4'), {codec: Codec.BROTLI9});
// @ts-expect-error PNG cannot use Brotli9
await api.compress(Media.png('a.png'), {codec: Codec.BROTLI9});
// @ts-expect-error bytes are not options
await api.compress(Media.png('a.png'), new Uint8Array());
await api.compressAsJpeg(Media.jpeg('a.jpg'), {quality: 0.7});
await api.compressAsJpeg(Media.heic('a.heic'), {quality: 0.8});
await api.compressAsJpeg(Media.webp('a.webp'), {quality: 0.9});
// @ts-expect-error quality is required
await api.compressAsJpeg(Media.webp('a.webp'));
// @ts-expect-error lossy JPEG does not accept a video
await api.compressAsJpeg(Media.mov('v.mov'), {quality: 0.8});
// @ts-expect-error a lossy quality setting does not belong to automatic selection
await api.compress(Media.jpeg('a.jpg'), {quality: 0.7});
if (restored.kind === MediaKind.PNG) await api.compress(restored, {codec: Codec.WEBP_LOSSLESS});
// @ts-expect-error use the named media kind
await api.compress({kind: 'png', input: 'a.png'});
// @ts-expect-error numeric kinds stay in the native bridge
await api.compress({kind: 1, input: 'a.png'});
// @ts-expect-error codec names must come from Codec
await api.compress(Media.png('a.png'), {codec: 'uncompressed'});
// @ts-expect-error codec IDs stay in the native bridge
await api.compress(Media.jpeg('a.jpg'), {codec: 4});
// @ts-expect-error capabilities use named codecs
await api.compress(Media.wav('a.wav'), {receiver: 15});
// @ts-expect-error DEFAULT is a strategy, not a receiver capability
await api.compress(Media.wav('a.wav'), {receiver: [Codec.DEFAULT]});
const supported = await api.capabilities();
if (supported.aac) await api.compressAsAac(Media.wav('voice.wav'));
if (supported.h264) await api.compressAsH264(Media.mov('clip.mov'));
if (supported.hevc) await api.compressAsHevc(Media.mov('clip.mov'));
// @ts-expect-error AAC input must be WAV
await api.compressAsAac(Media.audio('voice.m4a'));
// @ts-expect-error video conversion requires a MOV
await api.compressAsH264(Media.wav('voice.wav'));
// @ts-expect-error do not discard separate audio by accepting a prepared MP4
await api.compressAsHevc(Media.video('clip.mp4', 'voice.m4a'));
// @ts-expect-error codec support is read-only
supported.jpeg = false;

const inputBlob = new Blob(['example']);
const packetBlob: Blob = await api.compressBlob(MediaKind.RAW, inputBlob);
await api.compressBlob(MediaKind.PNG, inputBlob, {codec: Codec.PNG_EXACT});
await api.compressBlob(MediaKind.AUDIO, inputBlob, {codec: Codec.BROTLI9});
// @ts-expect-error Raw blobs cannot request a PNG transform.
await api.compressBlob(MediaKind.RAW, inputBlob, {codec: Codec.PNG_EXACT});
// @ts-expect-error Use MediaKind.RAW for an opaque recording.
await api.compressBlob(MediaKind.VIDEO, inputBlob);
// @ts-expect-error A path is not a Blob.
await api.compressBlob(MediaKind.RAW, 'file');
