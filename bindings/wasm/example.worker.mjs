import { MediaKind, loadWinkTransfer, Media } from './index.mjs';

async function testPngRoundTrip() {
  const transfer = await loadWinkTransfer(new URL('./wink_transfer.wasm', import.meta.url));
  const root = await navigator.storage.getDirectory();
  const canvas = new OffscreenCanvas(512, 256);
  const ctx = canvas.getContext('2d');
  ctx.fillStyle = '#16161f';
  ctx.fillRect(0, 0, 512, 256);
  ctx.fillStyle = '#ff3983';
  for (let x = 32; x < 512; x += 32) {
    ctx.fillRect(x - 8, 128 - (x % 97), 16, 2 * (x % 97));
  }
  const pixels = () => ctx.getImageData(0, 0, 512, 256).data;
  const original = pixels();
  const png = await canvas.convertToBlob({ type: 'image/png' });

  const name = crypto.randomUUID() + '.png';
  const file = await root.getFileHandle(name, { create: true });
  const files = [name];
  try {
    const writer = await file.createWritable();
    await writer.write(png);
    await writer.close();

    const packet = await transfer.compress(Media.png(name));
    files.push(packet.name);
    const restored = await transfer.restore(packet);
    files.push(restored.input);
    if (restored.kind !== MediaKind.PNG) throw Error('Expected a PNG');

    const read = async path => (await root.getFileHandle(path)).getFile();
    const packetSize = (await read(packet.name)).size;
    if (!packetSize) throw Error('Empty packet');
    const bitmap = await createImageBitmap(await read(restored.input));
    if (bitmap.width !== canvas.width || bitmap.height !== canvas.height) throw Error('Size changed');
    ctx.clearRect(0, 0, 512, 256);
    ctx.drawImage(bitmap, 0, 0);
    const result = pixels();
    const mismatch = original.findIndex((channel, i) => channel !== result[i]);
    if (mismatch !== -1) {
      const pixel = Math.floor(mismatch / 4);
      throw Error(`Pixel changed at (${pixel % canvas.width}, ${Math.floor(pixel / canvas.width)})`);
    }
    return { bitmap, packetSize, pngSize: png.size };
  } finally {
    await Promise.all(files.map(path => root.removeEntry(path)));
  }
}

try {
  const result = await testPngRoundTrip();
  self.postMessage(result, [result.bitmap]);
} catch (error) {
  self.postMessage({ error: String(error) });
}
