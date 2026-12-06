#!/usr/bin/env bash
# Mede os 4 vídeos no Docker local com os limites do Job (2 CPUs, 3 GiB) e confere o filtro
# também num vídeo em retrato. Sem efeito na AWS.
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IMAGEM=fiapx-poc-ffmpeg:local

"$DIR/gerar-videos.sh"
[[ -f "$DIR/videos/retrato.mp4" ]] || ffmpeg -hide_banner -loglevel error \
  -f lavfi -i testsrc2=size=2160x3840:rate=30:duration=3 -c:v libx264 -preset ultrafast \
  -pix_fmt yuv420p "$DIR/videos/retrato.mp4"
docker build -q -t "$IMAGEM" "$DIR" > /dev/null

echo "PoC do ffmpeg local, $(date -u +%FT%TZ), --cpus 2 --memory 3g"
echo "imagem: $(($(docker image inspect "$IMAGEM" --format '{{.Size}}') / 1048576)) MiB"
docker run --rm --entrypoint ffmpeg "$IMAGEM" -version | head -n1
for v in retrato 1min-720p 1min-1080p 5min-1080p 5min-4k; do
  docker run --rm --cpus 2 --memory 3g -v "$DIR/videos:/entrada:ro" "$IMAGEM" "/entrada/$v.mp4"
done
