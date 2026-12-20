import { Codec, Media, TransferPacket, loadWinkTransfer } from './index.mjs';
const api = await loadWinkTransfer('./wink_transfer.wasm');
const packet = await api.compress(Media.png('capture.png'));
const restored: Media = await api.restore(packet);
await api.restore(TransferPacket.open(packet.name));
await api.compress({...Media.video('a.mp4', 'b.m4a'), codec: Codec.BROTLI9});
await api.compress({...Media.png('a.png'), receiver: [Codec.ORIGINAL]});
// @ts-expect-error input must be an OPFS filename
Media.png(new Uint8Array());
// @ts-expect-error a filename is not a packet
await api.restore('packet');
// @ts-expect-error a byte array is not a packet
await api.restore(new Uint8Array());
// @ts-expect-error Brotli requires an audio track
await api.compress({...Media.video('a.mp4'), codec: Codec.BROTLI9});
// @ts-expect-error PNG cannot carry a separate audio track
await api.compress({...Media.png('a.png'), audio: 'b.m4a'});
// @ts-expect-error memory management stays internal
api.allocate(4);
