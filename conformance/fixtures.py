"""Generate offline media on macOS, validate with FFmpeg before distribution."""
from pathlib import Path
import argparse
import struct
import subprocess
import wave
import zlib
import png


def run(*args):
    subprocess.run(args, cwd=folder, check=True)


def ff(*args):
    run('ffmpeg', '-nostdin', '-v', 'error', '-xerror', *args)


def add(name, kind, file, audio='-'):
    cases.append((name, kind, file, audio))


def charts():
    for name, depth, alpha in [('rgb', 8, False), ('alpha', 8, True), ('deep', 16, True)]:
        def rows():
            for y in range(256):
                row = []
                for x in range(512):
                    pixel = [x % 256, y, (x + y) % 256]
                    if alpha:
                        pixel.append(x % 256)
                    row.extend(value * 257 if depth == 16 else value for value in pixel)
                yield row
        file = name + '.png'
        with (folder / file).open('wb') as out:
            png.Writer(512, 256, greyscale=False, alpha=alpha, bitdepth=depth).write(out, rows())
        add(name, 'png', file)
    run('sips', '-s', 'format', 'heic', 'rgb.png', '--out', 'photo.heic')
    run('sips', '-s', 'format', 'png', 'photo.heic', '--out', 'profile.png')
    ff('-i', 'rgb.png', '-frames:v', '1', 'photo.jpg')
    run('cwebp', '-quiet', 'rgb.png', '-o', 'photo.webp')
    for kind, file in [('png','profile.png'), ('jpeg','photo.jpg'), ('heic','photo.heic'), ('webp','photo.webp')]:
        add('photo-' + kind, kind, file)


def png_edges():
    # Keep the samples identical across each trio. The plain image must pass
    # through the pixel codec, the other two must retain their exact PNG bytes.
    profile = Path('/System/Library/ColorSync/Profiles/Display P3.icc').read_bytes()
    if profile[36:40] != b'acsp' or profile[16:20] != b'RGB ':
        raise ValueError('Expected an RGB ICC profile')
    extras = [('icc', b'iCCP', b'Display P3\0\0' + zlib.compress(profile)),
              ('text', b'tEXt', b'Description\0Transparent pixel preservation')]
    for depth in (8, 16):
        limit = (1 << depth) - 1
        def rows():
            for y in range(128):
                row = []
                for x in range(256):
                    # Vary RGB under zero alpha, including independent low bits
                    # at 16 bits so an 8-bit round trip cannot pass.
                    if depth == 16 and y == 0 and x < 2:
                        row.extend((0x0001, 0x0102, 0xfffe, 0) if x == 0 else
                                   (0xfffe, 0x0001, 0x0102, 1))
                        continue
                    row.extend(((x * 251 + 1) & limit, (y * 509 + 2) & limit,
                                ((x + y) * 127 + 3) & limit, 0 if x < 128 else 1 if x < 192 else limit))
                yield row

        key = f'hidden-{depth}'
        path = folder / (key + '.png')
        with path.open('wb') as out:
            png.Writer(256, 128, greyscale=False, alpha=True, bitdepth=depth).write(out, rows())
        add(key, 'png', path.name)
        with path.open('rb') as stream:
            chunks = list(png.Reader(file=stream).chunks())
        for label, tag, data in extras:
            key = f'{label}-{depth}'
            path = folder / (key + '.png')
            with path.open('wb') as out:
                png.write_chunks(out, [chunks[0], (tag, data), *chunks[1:]])
            add(key, 'png', path.name)


def idot_charts():
    # Match the two independently encoded bands of the Apple PNG encoder.
    def band(data, mode):
        encoder = zlib.compressobj(1, zlib.DEFLATED, -15)
        return encoder.compress(data) + encoder.flush(mode)

    def split(data):
        return [(b'IDAT', data[i:i+16384]) for i in range(0, len(data), 16384)]

    for depth in (8, 16):
        with (folder / f'icc-{depth}.png').open('rb') as stream:
            chunks = list(png.Reader(file=stream).chunks())
        rows = zlib.decompress(b''.join(data for tag, data in chunks if tag == b'IDAT'))
        half = len(rows) // 2
        first = split(b'\x78\x01' + band(rows[:half], zlib.Z_SYNC_FLUSH))
        last = split(band(rows[half:], zlib.Z_FINISH) + struct.pack('>I', zlib.adler32(rows)))
        offset = 40 + sum(12 + len(data) for _, data in first)
        index = struct.pack('>7I', 2, 0, 64, 40, 64, 64, offset)
        profile = (b'sRGB', b'\0') if depth == 8 else chunks[1]
        key = f'idot-{depth}'
        path = folder / (key + '.png')
        with path.open('wb') as out:
            png.write_chunks(out, [chunks[0], profile, (b'iDOT', index), *first, *last, (b'IEND', b'')])
        add(key, 'png', path.name)


def codec_cases():
    # Keep a valid XMP chunk so Brotli can reduce a WebP even on tiny charts.
    xml = '<x:xmpmeta xmlns:x="adobe:ns:meta/">' + ' ' * 4096 + '</x:xmpmeta>'
    path = folder / 'profile.xmp'
    path.write_text(xml)
    run('webpmux', '-set', 'xmp', path.name, 'photo.webp', '-o', 'profile.webp')
    path.unlink()
    files = {row[0]:row[1:] for row in cases}
    files['webp-xmp'] = ('webp','profile.webp','-')
    for codec, keys in [
        ('webp', ['rgb','alpha']),
        ('delta', ['deep']),
        ('png-exact', ['idot-8','idot-16']),
        ('delta-pcm', ['mono']),
        ('brotli', ['photo-jpeg','photo-heic','webp-xmp','mono','aac','h264-split','hevc-mov']),
        ('uncompressed', ['rgb','photo-jpeg','photo-heic','photo-webp','mono','aac','h264','h264-split','hevc-mov']),
    ]:
        for key in keys:
            cases.append((codec + '-' + key, *files[key], codec))


def clips():
    ff('-f','lavfi','-i','sine=frequency=523:sample_rate=48000:duration=2','tone.wav')
    ff('-i','tone.wav','-c:a','aac','tone.m4a')
    add('mono','wav','tone.wav')
    add('aac','audio','tone.m4a')
    for codec, encoder in [('h264','libx264'), ('hevc','libx265')]:
        video = codec + '.mp4'
        options = ['-tag:v','hvc1','-x265-params','pools=2:log-level=error'] if codec == 'hevc' else []
        ff('-f','lavfi','-i','testsrc2=size=480x270:rate=24:duration=2',
           '-c:v',encoder,'-threads','2','-pix_fmt','yuv420p',*options,video)
        if codec == 'h264':
            ff('-i', video, '-c', 'copy', 'silent.mov')
        add(codec,'video',video)
        add(codec+'-split','video',video,'tone.m4a')
        for ext, kind in [('mov','mov'),('mp4','video')]:
            file = codec+'-sound.'+ext
            ff('-i',video,'-i','tone.m4a','-c','copy',file)
            add(codec+'-'+ext,kind,file)


def stereo(size):
    file = f'stereo-{size}.wav'
    with wave.open(str(folder / file), 'wb') as wav:
        wav.setparams((2, 2, 48000, 0, 'NONE', 'NONE'))
        block = bytes(65536)
        left = size - 44
        while left:
            data = block[:left]
            wav.writeframesraw(data)
            left -= len(data)
    if (folder / file).stat().st_size != size:
        raise ValueError(file)
    add(f'wav-{size}', 'wav', file)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('root', type=Path)
    parser.add_argument('--stress', action='store_true')
    args = parser.parse_args()
    folder = args.root.resolve() / 'input'
    folder.mkdir(exist_ok=True, parents=True)
    if any(folder.iterdir()):
        parser.error('use an empty input directory')
    cases = []
    charts()
    png_edges()
    idot_charts()
    clips()
    # Produced with WinkTransfer.transcode on macOS, with synthetic input.
    for key, kind, file in [('av-aac16', 'audio', 'voice.m4a'),
                            ('av-hevc900', 'video', 'movie.mp4')]:
        (folder / file).write_bytes((Path(__file__).parent / 'recordings' / file).read_bytes())
        add(key, kind, file)
    stereo(10_000_000)
    codec_cases()
    if args.stress:
        for size in [4*2**20-4,4*2**20,4*2**20+4,64*2**20-4,64*2**20,64*2**20+4,100_000_000,2**30]:
            stereo(size)
    for file in sorted(folder.iterdir()):
        ff('-i',file.name,'-map','0:v?','-map','0:a?','-f','null','-')
    (folder / 'cases.tsv').write_text(''.join('\t'.join(row)+'\n' for row in cases))
    print(len(cases), 'verified media cases')
