#!/bin/sh
# StickS3 と同じ曲・譜面をスマホアプリ用に書き出す (app/assets/song.wav, chart.json)
set -e
cd "$(dirname "$0")/.."
mkdir -p build app/assets
c++ -std=c++17 -O2 -DMUSIC_SAMPLE_RATE=44100 -Itools/shim \
  tools/export_assets.cpp src/music.cpp src/game.cpp -o build/export_assets
./build/export_assets app/assets
