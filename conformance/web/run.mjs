import { createRequire } from 'node:module';
import { createServer } from 'node:http';
import { createReadStream, createWriteStream } from 'node:fs';
import { mkdir, readFile, readdir, stat } from 'node:fs/promises';
import { join, resolve, isAbsolute, dirname } from 'node:path';
import { randomUUID } from 'node:crypto';
import { pipeline } from 'node:stream/promises';
import { once } from 'node:events';

const playwright = createRequire(import.meta.url)('playwright-core');
const [root, action, id] = process.argv.slice(2);
const browserName = process.env.BROWSER || 'chromium';
const web = process.env.WINK_WEB;
function leaf(value) {
  if (!value || /[\\/:\0]/.test(value) || value === '.' || value === '..')
    throw Error(`Invalid filename: ${value}`);
  return value;
}
if (!web || !isAbsolute(root || '') || !['encode','decode'].includes(action) || !id)
  throw Error('Set WINK_WEB and run node conformance/web/run.mjs ABSOLUTE_ROOT encode|decode ID');
leaf(id);
if (!['chromium','firefox','webkit','chrome','msedge'].includes(browserName))
  throw Error('Invalid BROWSER');
const channel = ['chrome','msedge'].includes(browserName) ? browserName : undefined;
const browserType = playwright[channel ? 'chromium' : browserName];

const files = new Map([
  ['worker.mjs',new URL('./worker.mjs',import.meta.url)],
  ...['index.mjs','internal/wink.mjs','internal/mediabunny.min.mjs','wink_transfer.wasm'].map(name => [name,resolve(web,name)]),
]);
const outputs = new Map();
const jobs = [];
const senders = action === 'encode' ? [id] :
  (await readdir(join(root,'packets'),{withFileTypes:true})).filter(d => d.isDirectory()).map(d => leaf(d.name));
const input = join(root,'input');
const cases = (await readFile(join(input,'cases.tsv'),'utf8')).split(/\r?\n/).filter(Boolean);
const seen = new Set();
for (const line of cases) {
  const [key,kind,name,side,codec,...extra] = line.split('\t');
  if (extra.length || seen.has(key) || !['png','jpeg','heic','webp','wav','audio','video','mov'].includes(kind)
      || (side !== '-' && kind !== 'video')) throw Error(`Invalid case: ${line}`);
  leaf(key); leaf(name); leaf(side);
  seen.add(key);
  for (const sender of senders) {
    const packet = join(root,'packets',sender,key+'.wnkt');
    const folder = join(root,'restored',id,sender,key);
    const src = 'input-'+jobs.length;
    const dest = 'output-'+jobs.length;
    files.set(src,action === 'encode' ? join(input,name) : packet);
    outputs.set(dest,action === 'encode' ? packet : join(folder,'main'));
    if (side !== '-') {
      if (action === 'encode') files.set(src+'-audio',join(input,side));
      else outputs.set(dest+'-audio',join(folder,'audio'));
    }
    jobs.push({action,codec,key,kind,sender,src,dest,audio:side !== '-'});
  }
}
if (!jobs.length) throw Error('Empty test matrix');
if (action === 'encode' && process.env.WINK_CONVERSIONS === '1') {
  for (const [profile, name] of [['jpeg','photo.jpg'], ['aac','tone.wav'],
      ['h264','h264-sound.mov'], ['hevc','h264-sound.mov'],
      ['h264-silent','silent.mov'], ['hevc-silent','silent.mov']]) {
    const src = 'convert-'+profile;
    files.set(src,join(input,name));
    jobs.push({action:'convert',key:profile,sender:id,src});
  }
}
for (const file of files.values()) await stat(file);
for (const file of outputs.values()) await mkdir(dirname(file),{recursive:true});

// Only the selected files are reachable. A fresh loopback origin isolates OPFS.
const prefix = '/' + randomUUID() + '/';
const server = createServer(async (req,res) => {
  try {
    const route = req.url.startsWith(prefix) ? req.url.slice(prefix.length) : null;
    if (route === '' && req.method === 'GET') {
      res.setHeader('Content-Type','text/html');
      res.end('<!doctype html><link rel="icon" href="data:,"><title>Wink Transfer conformance</title>');
    } else if (req.method === 'GET' && files.has(route)) {
      const file = files.get(route);
      res.setHeader('Content-Type',route.endsWith('.mjs') ? 'text/javascript' :
        route.endsWith('.wasm') ? 'application/wasm' : 'application/octet-stream');
      res.setHeader('Content-Length',(await stat(file)).size);
      res.setHeader('Cache-Control','no-store');
      await pipeline(createReadStream(file),res);
    } else if (req.method === 'PUT' && outputs.has(route)) {
      const file = outputs.get(route);
      const offset = Number(req.headers['x-offset']);
      if (offset !== 0 && offset !== (await stat(file)).size) throw Error('Bad output offset');
      await pipeline(req,createWriteStream(file,{flags:offset ? 'a' : 'w'}));
      res.writeHead(204).end();
    } else res.writeHead(404).end();
  } catch (error) {
    console.error(error);
    if (!res.headersSent) res.writeHead(500).end();
    else res.destroy();
  }
});
server.listen(0,'127.0.0.1');
await once(server,'listening');
let browser;
try {
  browser = await browserType.launchPersistentContext("",{channel,executablePath:process.env.WINK_BROWSER_PATH || undefined});
  console.log(browserName,browser.browser().version(),action,id,jobs.length,'cases');
  const page = await browser.newPage();
  page.on('console',message => console.log(message.text()));
  await page.goto('http://127.0.0.1:'+server.address().port+prefix);
  await page.evaluate(jobs => new Promise((resolve,reject) => {
    const worker = new Worker('./worker.mjs',{type:'module'});
    worker.onerror = event => reject(Error(event.message || 'Worker failed to load'));
    worker.onmessage = ({data}) => data.error ? reject(Error(data.error)) : resolve();
    worker.postMessage(jobs);
  }),jobs);
  for (const file of outputs.values()) if (!(await stat(file)).size) throw Error('Empty output: '+file);
} finally {
  await browser?.close();
  server.close();
}
