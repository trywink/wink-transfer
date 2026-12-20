#!/bin/sh
# macOS: FFmpeg, sips and cwebp with TIFF support. Sizes use decimal MB.
set -eu
[ "$#" -eq 1 ] || { echo "Usage: $0 OUTPUT_DIRECTORY" >&2; exit 2; }
mkdir -p "$1"
out=$(CDPATH= cd -- "$1" && pwd)
work=$(mktemp -d "$out/.images-XXXXXXXX")
trap 'rm -rf "$work"' EXIT

# All three encoders receive the same 4608 × 3072 test chart with seeded grain.
ffmpeg -v error -filter_threads 1 -f lavfi -i testsrc2=size=4608x3072:rate=1 \
    -vf 'noise=alls=55:all_seed=137:allf=u,format=rgb24' \
    -frames:v 1 -compression_algo raw -update 1 "$work/source.tiff"
sips -s format jpeg -s formatOptions 90 "$work/source.tiff" --out "$work/frame.jpg" >/dev/null
sips -s format heic -s formatOptions 88 "$work/source.tiff" --out "$work/frame.heic" >/dev/null
cwebp -quiet -q 98 -m 2 "$work/source.tiff" -o "$work/frame.webp"

for image in "$work"/frame.*; do
    size=$(wc -c < "$image")
    echo "${image##*/} $size bytes"
    if [ "$size" -lt 9000000 ] || [ "$size" -gt 11000000 ]; then
        echo "Expected 9–11 MB. Check encoder versions." >&2
        exit 1
    fi
done
mv "$work"/frame.* "$out/"
