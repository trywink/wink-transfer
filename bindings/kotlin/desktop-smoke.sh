#!/bin/sh
# macOS fixture generator. Run build.sh first.
set -eu
cd "$(dirname "$0")"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
ffmpeg -v error -f lavfi -i testsrc2=size=128x128 -frames:v 1 "$work/image.jpg"
cwebp -quiet "$work/image.jpg" -o "$work/image.webp"
sips -s format heic "$work/image.jpg" --out "$work/image.heic" >/dev/null
ffmpeg -v error -f lavfi -i sine -t 1 "$work/sound.wav"
ffmpeg -v error -f lavfi -i testsrc2=size=128x128 -i "$work/sound.wav" -t 1 -c:v mpeg4 -c:a pcm_s16le "$work/movie.mov"
"${KOTLINC:-kotlinc}" -cp build/wink-transfer.jar DesktopSmoke.kt -include-runtime -d "$work/check.jar"
"$JAVA_HOME/bin/java" -Djava.library.path=build -cp "build/wink-transfer.jar:$work/check.jar" DesktopSmokeKt "$(command -v ffmpeg)" "$work"
check_codec() {
    test "$(ffprobe -v error -select_streams "$2" -show_entries stream=codec_name -of csv=p=0 "$work/$1-result/main")" = "$3"
}
for image in jpg webp heic; do check_codec "$image" v:0 mjpeg; done
check_codec wav a:0 aac
check_codec mov v:0 h264
check_codec mov a:0 aac
