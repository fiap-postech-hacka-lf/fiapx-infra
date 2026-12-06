#!/usr/bin/env bash
# Gera os 4 vídeos sintéticos da PoC (testsrc2 + ruído: pior caso para o PNG), H.264 30 fps,
# todos abaixo de 500 MB. Ficam em poc/ffmpeg/videos/ (fora do git).
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/videos"
mkdir -p "$DIR"

# gerar <nome> <resolução> <segundos> <bitrate máximo>
gerar() {
  local destino="$DIR/$1.mp4"
  [[ -f "$destino" ]] && { echo "$1: já existe"; return; }
  ffmpeg -hide_banner -loglevel error -f lavfi -i "testsrc2=size=$2:rate=30:duration=$3" \
    -vf 'noise=alls=20:allf=t+u' -c:v libx264 -preset ultrafast -pix_fmt yuv420p \
    -b:v "$4" -maxrate "$4" -bufsize "$4" -f mp4 "$destino.parcial"
  mv "$destino.parcial" "$destino"
  echo "$1: $(stat -c %s "$destino") bytes"
}

gerar 1min-720p 1280x720 60 5M
gerar 1min-1080p 1920x1080 60 10M
gerar 5min-1080p 1920x1080 300 12M
gerar 5min-4k 3840x2160 300 12M
