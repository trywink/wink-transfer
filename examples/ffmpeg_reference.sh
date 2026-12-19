#!/bin/sh
# Local reference adapter; output directory must not already exist.
set -eu
mode=${1:?prepare or reconstruct}
out=${2:?new output directory}
case "$mode" in
prepare)
  mkdir "$out"
  ffmpeg -hide_banner -loglevel error -f lavfi -i testsrc2=size=320x240:rate=24 -f lavfi -i sine=frequency=440:sample_rate=48000 -t 2 -c:v libx265 -x265-params pools=2:frame-threads=1:log-level=error -b:v 900k -tag:v hvc1 -an "$out/video.mp4"
  ffmpeg -hide_banner -loglevel error -f lavfi -i sine=frequency=440:sample_rate=48000 -t 2 -ar 24000 -ac 1 -c:a aac -b:a 16k -vn "$out/audio.m4a"
  ;;
reconstruct)
  source_dir=${3:?prepared directory}
  mkdir "$out"
  ffmpeg -hide_banner -loglevel error -i "$source_dir/video.mp4" -i "$source_dir/audio.m4a" -map 0:v:0 -map 1:a:0 -c copy "$out/reconstructed.mp4"
  ;;
*) exit 2;;
esac
