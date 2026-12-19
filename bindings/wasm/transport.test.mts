// Compile with tsc --strict --noEmit --module nodenext --lib es2022,dom
import { Kind, type Wink } from './wink.mjs';
export function webTransport(api: Wink, socket: WebSocket, video: Uint8Array, voice: Uint8Array) {
  const packet = api.compress({kind: Kind.VIDEO, input: video, audio: voice});
  const decoded = api.decompress(packet);
  socket.send(packet);
  return [new Blob([packet]), new Response(decoded.main), new Blob([decoded.audio])];
}
function typeErrors(api: Wink, video: Uint8Array, voice: Uint8Array) {
  // @ts-expect-error only video has an additional track
  api.compress({kind: Kind.PNG, input: video, audio: voice});
  // @ts-expect-error path and memory inputs cannot be mixed
  api.compress({kind: Kind.VIDEO, input: "video", audio: voice});
}
