import { Codec, Media, MediaKind, TransferPacket, loadWinkTransfer } from './index.mjs';

async function download(root,name,url) {
  const response = await fetch(url);
  if (!response.ok) throw Error(`GET ${url} failed: ${response.status}`);
  const reader = response.body.getReader();
  const file = await root.getFileHandle(name,{create:true});
  const handle = await file.createSyncAccessHandle();
  try {
    let at = 0;
    for (;;) {
      const {value,done} = await reader.read();
      if (done) break;
      for (let offset=0;offset<value.length;) {
        const n = handle.write(value.subarray(offset),{at});
        if (!n) throw Error('Short OPFS write');
        offset+=n;
        at+=n;
      }
    }
    if (!at || at !== Number(response.headers.get('content-length'))) throw Error('Incomplete file');
    handle.flush();
  } finally { handle.close(); }
}

async function upload(root,name,url) {
  const file = await (await root.getFileHandle(name)).getFile();
  const chunk = 4*1024*1024;
  for (let at=0;at<file.size;at+=chunk) {
    const response = await fetch(url,{method:'PUT',headers:{'X-Offset':String(at)},
      body:file.slice(at,at+chunk)});
    if (!response.ok) throw Error(`PUT ${url} failed: ${response.status}`);
  }
}

async function convert(api,root,key,src) {
  const profile = key.split('-')[0];
  const available = await api.capabilities();
  if (typeof available[profile] !== 'boolean') throw Error('Missing capability '+profile);
  if (!available[profile]) return 'UNAVAILABLE';
  await download(root,'source',src);
  const encode = {
    jpeg: () => api.compressAsJpeg(Media.jpeg('source'), {quality:0.8}),
    aac: () => api.compressAsAac(Media.wav('source')),
    h264: () => api.compressAsH264(Media.mov('source')),
    hevc: () => api.compressAsHevc(Media.mov('source')),
  };
  let packet;
  try {
    packet = await encode[profile]();
  } catch (error) {
    // A reference encoder probe cannot guarantee support for the source tracks.
    if (error.code === 'codecUnavailable') return 'UNAVAILABLE FOR INPUT';
    throw error;
  }
  const restored = await api.restore(packet);
  const expected = profile === 'jpeg' ? MediaKind.JPEG : profile === 'aac' ? MediaKind.AUDIO : MediaKind.VIDEO;
  if (restored.kind !== expected) throw Error('Unexpected converted kind');
  const output = await (await root.getFileHandle(restored.input)).getFile();
  const header = new Uint8Array(await output.slice(0,12).arrayBuffer());
  if (profile === 'jpeg') {
    if (header[0] !== 255 || header[1] !== 216) throw Error('Missing JPEG marker');
    (await createImageBitmap(output)).close();
  } else if (String.fromCharCode(...header.slice(4,8)) !== 'ftyp') {
    throw Error('Missing MP4 file type');
  } else {
    const {Input, BlobSource, MP4} = await import('./internal/mediabunny.min.mjs');
    const result = new Input({source:new BlobSource(output),formats:[MP4]});
    try {
      const video = await result.getVideoTracks();
      const audio = await result.getAudioTracks();
      if (video.length !== (profile === 'aac' ? 0 : 1) ||
          audio.length !== (key.endsWith('-silent') ? 0 : 1) ||
          (video.length && await video[0].getCodec() !== (profile === 'hevc' ? 'hevc' : 'avc')) ||
          (audio.length && await audio[0].getCodec() !== 'aac'))
        throw Error('Wrong codec or missing media track');
    } finally { result.dispose(); }
  }
  return 'RESTORED';
}

async function run(api,root,{src,dest,kind,audio,action,codec}) {
  await download(root,'source',src);
  if (action === 'encode') {
    if (audio) await download(root,'audio',src+'-audio');
    const media = audio ? Media.video('source','audio') : Media[kind]('source');
    const selection = new Map([
      [undefined, Codec.DEFAULT], ['uncompressed', Codec.UNCOMPRESSED],
      ['webp', Codec.WEBP_LOSSLESS], ['delta', Codec.DELTA_BROTLI6], ['brotli', Codec.BROTLI9],
      ['png-exact', Codec.PNG_EXACT], ['delta-pcm', Codec.DELTA_PCM],
    ]);
    if (!selection.has(codec)) throw Error('Unknown codec');
    const packet = await api.compress(media, {codec: selection.get(codec)});
    await upload(root,packet.name,dest);
  } else {
    const restored = await api.restore(TransferPacket.open('source'));
    if (restored.kind !== MediaKind[kind.toUpperCase()] || Boolean(restored.audio) !== audio)
      throw Error('Restored kind or track count differs');
    await upload(root,restored.input,dest);
    if (audio) await upload(root,restored.audio,dest+'-audio');
  }
}

self.onmessage = async ({data}) => {
  let label = 'initialization';
  try {
    const api = await loadWinkTransfer('./wink_transfer.wasm');
    const root = await navigator.storage.getDirectory();
    for (const job of data) {
      label = job.sender+'/'+job.key;
      const status = job.action === 'convert'
        ? await convert(api,root,job.key,job.src)
        : await run(api,root,job) ?? 'PASS';
      // This worker runs in a new browser context dedicated to this test.
      for await (const name of root.keys()) await root.removeEntry(name);
      console.log(status+' '+label);
    }
    self.postMessage({});
  } catch (error) { self.postMessage({error:label+' '+String(error)+'\n'+error.stack}); }
};
