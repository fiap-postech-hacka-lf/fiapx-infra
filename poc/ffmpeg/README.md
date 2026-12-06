# PoC do ffmpeg (T3.10)

Rodada em 2026-12-06. Imagem: Temurin 21 JRE (noble) + ffmpeg 6.1.1, 981 MiB.

`poc/ffmpeg/rodar-local.sh` (gera os vídeos e mede no Docker) e, com o cluster ligado e o bucket da PoC criado, `rodar-eks.sh` (depois `rodar-eks.sh --limpar`).

## Local (`--cpus 2 --memory 3g`)

| Vídeo (arquivo) | ffmpeg | RSS pico | cgroup pico | Disco pico | Zip `STORED` / `DEFLATED` (tempo) |
|---|---|---|---|---|---|
| 1 min 720p (36 MiB) | 5,5 s | 95 MiB | 116 MiB | 81 MiB | 22 / 22 MiB (0,1 / 1,2 s) |
| 1 min 1080p (72 MiB) | 11,6 s | 146 MiB | 175 MiB | 167 MiB | 47 / 46 MiB (0,3 / 2,2 s) |
| 5 min 1080p (430 MiB) | 62,3 s | 148 MiB | 298 MiB | 969 MiB | 269 / 265 MiB (9,2 / 31,3 s) |
| 5 min 4K (429 MiB) | 104,7 s | 233 MiB | 963 MiB | 820 MiB | 195 / 193 MiB (1,0 / 7,6 s) |

## EKS (t3.medium; requests 500m/1Gi, limits 2/3Gi)

| Vídeo | ffmpeg | CPU média | RSS pico | cgroup pico | Disco pico | Zip `STORED` / `DEFLATED` (tempo) | Frames |
|---|---|---|---|---|---|---|---|
| 1 min 720p | 4,5 s | 192% | 83 MiB | 71 MiB | 81 MiB | 22 / 22 MiB (0,1 / 0,9 s) | 60 |
| 1 min 1080p | 10,2 s | 193% | 114 MiB | 145 MiB | 167 MiB | 47 / 46 MiB (0,2 / 1,8 s) | 60 |
| 5 min 1080p | 56,6 s | 194% | 116 MiB | 849 MiB | 969 MiB | 269 / 265 MiB (1,0 / 11,0 s) | 300 |
| 5 min 4K | 103,6 s | 192% | 175 MiB | 591 MiB | 820 MiB | 195 / 193 MiB (0,7 / 7,7 s) | 300 |
| 2 × 5 min 1080p no mesmo nó | 118,7 s cada | 95% cada | 115 MiB | 858 MiB | 969 MiB cada | 269 / 265 MiB (2–3 / 15 s) | 300 |

Pico de CPU no `kubectl top`: ~1950m sozinho, ~990m em par. O cgroup pico inclui cache de página.

## Filtro (RP05)
Confirmado: 720p fica 1280×720, 1080p fica 1920×1080, 4K vira 1920×1080 e retrato 2160×3840 vira 1080×1920.

## Limites do que foi medido
- Os PNGs sintéticos ficaram com ~0,9 MB por frame, abaixo dos ~3 MB estimados na QD-01: o disco medido **não é** o pior caso.
- Teste curto: não mostra o esgotamento dos créditos de CPU do t3.medium.
- A memória da JVM do Processador não entra na medição.
- Tempos sem download e upload.

## QF3-04 (decidida em 2026-12-06)
CPU **500m** / 2 (a primeira proposta, 700m, não garantia 4 workers: ver a RFC-H-01 no `fiapx-arquitetura`); memória 768Mi / 1536Mi; `ephemeral-storage` 2Gi / 4Gi; `maxReplicaCount` 4; zip `STORED` (ganho do `DEFLATED` de 1 a 2%).
