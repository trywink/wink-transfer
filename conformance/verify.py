"""Verify every expected sender, receiver and media case, including separate audio."""
import argparse
import hashlib
from pathlib import Path
import png


# Default selection must actually exercise both pixel codecs. Metadata-bearing
# images must preserve every byte, including when using the two-band codec.
# Every default case is here: one that ends in another codec, because its file
# changed, no longer tests what it was made for.
EXPECTED_CODEC = {
    'rgb': 1, 'alpha': 1, 'deep': 2, 'photo-png': 0, 'wav-10000000': 3,
    'idot-8': 4, 'idot-16': 4, 'mono': 5,
    'hidden-8': 1, 'hidden-16': 2,
    'icc-8': 0, 'icc-16': 0, 'text-8': 0, 'text-16': 0,
    'photo-jpeg': 3, 'photo-heic': 3, 'photo-webp': 0,
    'aac': 3, 'av-aac16': 3, 'av-hevc900': 0,
    'h264': 0, 'h264-split': 3, 'h264-mov': 3, 'h264-mp4': 0,
    'hevc': 0, 'hevc-split': 3, 'hevc-mov': 3, 'hevc-mp4': 0,
}


def digest(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').digest()


# Most clients restore a chart to the same bytes: decode each content once.
decoded = {}


def pixels(path):
    key = digest(path)
    if key not in decoded:
        decoded[key] = decode(path)
    return decoded[key]


def decode(path):
    with path.open('rb') as stream:
        width, height, rows, info = png.Reader(file=stream).read()
        checksum = hashlib.sha256()
        for row in rows:
            checksum.update(bytes(row))
        return width, height, info['bitdepth'], info['planes'], checksum.digest()


def check(condition, path):
    if not condition:
        raise ValueError(f'Missing or inconsistent media: {path}')


def verify(root, senders, receivers):
    folder = root / 'input'
    cases = (folder / 'cases.tsv').read_text().splitlines()
    check(cases and len(set(senders)) == len(senders) and len(set(receivers)) == len(receivers), root)
    check({d.name for d in (root / 'packets').iterdir() if d.is_dir()} == set(senders), root / 'packets')
    for line in cases:
        key, kind, name, audio, *choice = line.split('\t')
        main = folder / name
        side = folder / audio if audio != '-' else None
        size = main.stat().st_size + (side.stat().st_size if side else 0)
        expected = digest(main)
        image = pixels(main) if kind == 'png' else None
        sound = digest(side) if side else None
        for sender in senders:
            packet = root / 'packets' / sender / (key + '.wnkt')
            with packet.open('rb') as stream:
                prefix = stream.read(6)
            check(prefix[:5] == b'WNKT' + bytes([2 if size > 64*2**20 else 1]), packet)
            if choice:
                codec, = choice
                check(prefix[5] == {'uncompressed':0,'webp':1,'delta':2,'brotli':3,'png-exact':4,'delta-pcm':5}[codec], packet)
            if key in EXPECTED_CODEC:
                check(prefix[5] == EXPECTED_CODEC[key], packet)
            for receiver in receivers:
                out = root / 'restored' / receiver / sender / key
                check({p.name for p in out.iterdir()} == ({'main','audio'} if side else {'main'}), out)
                if image and prefix[4] == 1 and prefix[5] in (1, 2):
                    check(pixels(out / 'main') == image, out)
                else:
                    check(digest(out / 'main') == expected, out)
                if side:
                    check(digest(out / 'audio') == sound, out)
    print(f'PASS: {len(cases)} cases × {len(senders)} senders × {len(receivers)} receivers'
          f' = {len(cases)*len(senders)*len(receivers)} restorations')


if __name__ == '__main__':
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument('root', type=Path)
    cli.add_argument('--senders', nargs='+', required=True)
    cli.add_argument('--receivers', nargs='+')
    args = cli.parse_args()
    verify(args.root, args.senders, args.receivers or args.senders)
