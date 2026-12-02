#!/bin/bash
# 使い方: sheets.sh <assets/export> <出力先>
set -euo pipefail
X=$1; E=$2; mkdir -p "$E/full" "$E/sheets"
over() { ffmpeg -nostdin -v error -y -f lavfi -i "color=c=0x${1}:s=1024x1024,format=rgb24" -i "${2}" -filter_complex "[0][1]overlay=format=gbrp,format=rgb24" -frames:v 1 -update 1 "${3}"; }
for k in creature planet; do for f in "$X/$k"/*.png; do n=$(basename "$f" .png); over 0a1440 "$f" "$E/full/$k-$n-navy.png"; over d8f0f8 "$f" "$E/full/$k-$n-light.png"; over 808080 "$f" "$E/full/$k-$n-gray.png"; done; done
grid() { local out=$1 cols=$2 cell=$3; shift 3; local n=$# args=() fc="" ins="" lay="" i=0 f; for f in "$@"; do args+=(-i "$f"); fc+="[${i}]scale=${cell}:${cell}:flags=lanczos,format=rgb24[v${i}];"; ins+="[v${i}]"; lay+="$(( (i % cols) * cell ))_$(( (i / cols) * cell ))|"; i=$((i+1)); done; ffmpeg -nostdin -v error -y "${args[@]}" -filter_complex "${fc}${ins}xstack=inputs=${n}:layout=${lay%|}:fill=black,format=rgb24" -frames:v 1 -update 1 "$out"; }
C="aquaris-fish aquaris-jellyfish aquaris-shrimp aquaris-garden-eel aquaris-ray sangorum-clownfish sangorum-butterflyfish sangorum-crab sangorum-nudibranch sangorum-seahorse sangorum-seadragon bubbleleaf-pufferfish bubbleleaf-flyingfish bubbleleaf-clione bubbleleaf-shell bubbleleaf-comb-jelly bubbleleaf-man-o-war bubbleleaf-siphonophore"
for bg in navy light; do a=(); for n in $C; do a+=("$E/full/creature-$n-$bg.png"); done; grid "$E/sheets/creature18-$bg.png" 6 320 "${a[@]}"; done
a=(); for n in aquaris-jellyfish bubbleleaf-clione bubbleleaf-comb-jelly bubbleleaf-man-o-war bubbleleaf-siphonophore; do a+=("$E/full/creature-$n-navy.png"); done; grid "$E/sheets/floating5-navy.png" 5 400 "${a[@]}"
a=(); for n in aquaris sangorum bubbleleaf; do a+=("$E/full/planet-$n-navy.png"); done; grid "$E/sheets/planet3-navy.png" 3 512 "${a[@]}"; grid "$E/sheets/planet3-64px-navy.png" 3 64 "${a[@]}"
args=(); fc=""; i=0; for n in aquaris sangorum bubbleleaf lounge space; do args+=(-i "$X/background/$n.png"); fc+="[${i}]scale=370:800:flags=lanczos,format=rgb24[v${i}];"; i=$((i+1)); done; ffmpeg -nostdin -v error -y "${args[@]}" -filter_complex "${fc}[v0][v1][v2][v3][v4]hstack=inputs=5" -frames:v 1 -update 1 "$E/sheets/background5.png"
zoom() { ffmpeg -nostdin -v error -y -i "$1" -vf "crop=$2,scale=1024:-1:flags=neighbor" -frames:v 1 -update 1 "$3"; }
for bg in navy light; do zoom "$E/full/creature-sangorum-nudibranch-$bg.png" 340:256:300:350 "$E/sheets/zoom-nudibranch-back-$bg.png"; zoom "$E/full/creature-sangorum-nudibranch-$bg.png" 260:300:750:350 "$E/sheets/zoom-nudibranch-head-$bg.png"; zoom "$E/full/creature-bubbleleaf-flyingfish-$bg.png" 480:360:540:380 "$E/sheets/zoom-flyingfish-head-$bg.png"; done
