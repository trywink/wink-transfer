#!/bin/sh
# macOS, Samantha voice and FFmpeg with libx264. Sizes are decimal bytes.
set -eu
: "${1:?Usage: benchmark-av.sh OUTPUT_DIRECTORY}"
mkdir -p "$1"
out=$(CDPATH= cd -- "$1" && pwd)
tmp=$(mktemp -d "$out/.benchmark-av-XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
ff() { ffmpeg -nostdin -hide_banner -loglevel error -y "$@"; }

# A scripted voice note with numbered paragraphs.
for minute in 1 2 3 4 5 6 7 8; do
    echo "Test recording number $minute. Open the dashboard and select the blue chart. Scroll down to the last week and switch from daily totals to the monthly average. The graph should keep its position when you go back. Please check the labels on a small screen and repeat the same steps in landscape mode."
done > speech.txt
say -v Samantha -r 165 -f speech.txt -o speech.aiff
ff -i speech.aiff -t 104 -ar 48000 -ac 1 -c:a pcm_s16le note.wav

# A moving test pattern, encoded once for both containers.
for pass in 1 2; do
    dest=/dev/null
    if [ "$pass" = 2 ]; then dest=clip.mp4; fi
    ff -f lavfi -i 'testsrc2=size=960x540:rate=30:duration=20' -an \
        -c:v libx264 -preset veryfast -threads 4 -pix_fmt yuv420p -b:v 3900k -pass "$pass" -f mp4 "$dest"
done
ff -i clip.mp4 -i note.wav -map 0:v -map 1:a -c:v copy -c:a aac -b:a 96k -shortest clip.mov

# Synthesized stereo arpeggio with a decaying envelope and bass line.
ff -f lavfi -i "aevalsrc='0.36*exp(-4*mod(t,0.25))*sin(2*PI*220*pow(2,mod(floor(4*t)*5,12)/12)*t)+0.15*sin(2*PI*110*t)|0.28*exp(-3*mod(t,0.5))*sin(2*PI*440*pow(2,mod(floor(2*t)*7,12)/12)*t)+0.18*sin(2*PI*165*t)':s=48000:d=312" \
    -c:a aac -b:a 256k music.m4a

for file in note.wav music.m4a clip.mp4 clip.mov; do
    size=$(wc -c < "$file")
    echo "$file $size"
    if [ "$size" -lt 9000000 ] || [ "$size" -gt 11000000 ]; then
        echo "$file outside 9–11 MB" >&2
        exit 1
    fi
done
ff -i clip.mov -vn -c:a copy narration.m4a
mv -f note.wav music.m4a clip.mp4 clip.mov narration.m4a "$out/"
