#!/bin/zsh
set -e
cd "$(dirname "$0")/.."
for base in /opt/homebrew/opt/ffmpeg /usr/local/opt/ffmpeg /opt/homebrew/opt/ffmpeg@7; do
    if [[ -f "$base/include/libavformat/avformat.h" ]]; then
        clang -O3 -Wall -I"$base/include" -L"$base/lib" Tools/program-encoder.c -lavformat -lavcodec -lavutil -lswresample -lswscale -o "$1"
        exit 0
    fi
done
echo "FFmpeg avec bibliothèques de développement absent. Sorties encodées indisponibles." >&2
