#!/usr/bin/env bash
# Roda dentro da imagem da PoC: medir.sh <vídeo>. Extrai 1 frame/s (lado menor <= 1080, sem
# ampliar), compacta STORED e DEFLATED e imprime uma linha RESULTADO com os números.
set -euo pipefail

ENTRADA="$1"
TRABALHO=$(mktemp -d /dados/medir.XXXXXX)
trap 'rm -rf "$TRABALHO"' EXIT
mkdir "$TRABALHO/frames"

FILTRO="fps=1,scale=w='if(lte(iw,ih),min(iw,1080),-2)':h='if(lte(iw,ih),-2,min(ih,1080))'"

# cgroup v2: CPU usada (µs) pelo contêiner; vazio se não houver o arquivo.
cpu_usec() { awk '/^usage_usec/ {print $2}' /sys/fs/cgroup/cpu.stat 2> /dev/null || true; }
agora() { date +%s.%N; }
delta() { awk -v a="$1" -v b="$2" 'BEGIN {printf "%.1f", b - a}'; }
dimensoes() { ffprobe -v error -select_streams v:0 -show_entries stream=width,height -of csv=s=x:p=0 "$1"; }

origem=$(dimensoes "$ENTRADA")
duracao=$(ffprobe -v error -show_entries format=duration -of default=nw=1:nk=1 "$ENTRADA")
formato=$(ffprobe -v error -show_entries format=format_name -of default=nw=1:nk=1 "$ENTRADA")
echo "entrada: $(basename "$ENTRADA") formato=$formato duracao=${duracao}s resolucao=$origem bytes=$(stat -c %s "$ENTRADA")"

c0=$(cpu_usec); t0=$(agora)
/usr/bin/time -v -o "$TRABALHO/time.txt" \
  ffmpeg -hide_banner -loglevel error -protocol_whitelist file -i "$ENTRADA" -vf "$FILTRO" \
  "$TRABALHO/frames/%04d.png"
t1=$(agora); c1=$(cpu_usec)

frames=$(find "$TRABALHO/frames" -name '*.png' | wc -l)
saida=$(dimensoes "$TRABALHO/frames/0001.png")
rss=$(awk -F': ' '/Maximum resident set size/ {printf "%.0f", $2 / 1024}' "$TRABALHO/time.txt")
cpu_pct=$(awk -F': ' '/Percent of CPU/ {print $2}' "$TRABALHO/time.txt")
cpu_s=$([[ -n "$c0" ]] && awk -v a="$c0" -v b="$c1" 'BEGIN {printf "%.1f", (b - a) / 1e6}' || echo "-")
bytes_frames=$(du -sb "$TRABALHO/frames" | cut -f1)

cd "$TRABALHO/frames"
z0=$(agora); zip -q -0 ../stored.zip ./*.png; z1=$(agora)
zip -q -6 ../deflated.zip ./*.png; z2=$(agora)
cd /dados
stored=$(stat -c %s "$TRABALHO/stored.zip")
deflated=$(stat -c %s "$TRABALHO/deflated.zip")
# Pico de disco do Processador: vídeo + frames + um zip.
disco=$(($(stat -c %s "$ENTRADA") + bytes_frames + stored))
mib() { echo $(($1 / 1048576)); }
cg_pico=$(cat /sys/fs/cgroup/memory.peak 2> /dev/null || echo 0)

echo "RESULTADO video=$(basename "$ENTRADA" .mp4) origem=$origem frame=$saida frames=$frames" \
  "ffmpeg_s=$(delta "$t0" "$t1") cpu_media=$cpu_pct cpu_s=$cpu_s rss_pico_mib=$rss" \
  "cgroup_pico_mib=$(mib "$cg_pico") disco_pico_mib=$(mib "$disco")" \
  "zip_stored_mib=$(mib "$stored") stored_s=$(delta "$z0" "$z1")" \
  "zip_deflated_mib=$(mib "$deflated") deflated_s=$(delta "$z1" "$z2")" \
  "ganho_deflated_pct=$(awk -v s="$stored" -v d="$deflated" 'BEGIN {printf "%.1f", 100 * (s - d) / s}')"
