import { Media, MediaKind, TransferPacket, loadWinkTransfer } from './index.mjs';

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

async function run(api,root,{src,dest,kind,audio,action}) {
  await download(root,'source',src);
  if (action === 'encode') {
    if (audio) await download(root,'audio',src+'-audio');
    const media = audio ? Media.video('source','audio') : Media[kind]('source');
    const packet = await api.compress(media);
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
      await run(api,root,job);
      // This worker runs in a new browser context dedicated to this test.
      for await (const name of root.keys()) await root.removeEntry(name);
      console.log('PASS '+label);
    }
    self.postMessage({});
  } catch (error) { self.postMessage({error:label+' '+String(error)+'\n'+error.stack}); }
};
