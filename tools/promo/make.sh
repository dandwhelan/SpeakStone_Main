#!/usr/bin/env bash
# Builds every promo video into out/. Needs ffmpeg, node with playwright, python with numpy, scipy and opencv-python-headless.
set -e
cd "$(dirname "$0")"; mkdir -p out
python3 clean.py; python3 build_scenes.py; python3 audio.py
for v in ${@:-community reading vertical trailer}; do
  node render.js $v
  ffmpeg -y -v error -framerate 30 -i frames_$v/%05d.jpg -i $v.wav -af loudnorm=I=-14:TP=-1.5:LRA=11,aresample=48000 \
    -c:v libx264 -preset medium -crf 18 -pix_fmt yuv420p -c:a aac -b:a 192k -shortest -movflags +faststart out/speakstone_$v.mp4
  rm -rf frames_$v
done
