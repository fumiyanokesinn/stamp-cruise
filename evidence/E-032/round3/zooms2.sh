#!/bin/bash
# 6 枚の頭の拡大（紺と明るい背景、どれも 340x340 を 3 倍）
set -euo pipefail
E=$1; mkdir -p "$E/sheets"
z() { for bg in navy light; do ffmpeg -nostdin -v error -y -i "$E/full/creature-$1-$bg.png" -vf "crop=340:340:$2:$3,scale=1020:-1:flags=lanczos" -frames:v 1 -update 1 "$E/sheets/head-$1-$bg.png"; done; }
z sangorum-nudibranch 684 350
z bubbleleaf-flyingfish 684 400
z bubbleleaf-shell 560 480
z sangorum-crab 560 340
z bubbleleaf-pufferfish 640 340
z aquaris-shrimp 660 340
