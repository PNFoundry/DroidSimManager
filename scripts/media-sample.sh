#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
# Optional regeneration. Release builds copy the existing test clip.
ffmpeg -v error -y -f lavfi -i "testsrc2=size=480x270:rate=24:duration=6" \
  -f lavfi -i "sine=frequency=440:sample_rate=48000:duration=6" \
  -af "volume=0.28,afade=in:d=0.2,afade=out:st=5.5:d=0.5" \
  -c:v libx264 -pix_fmt yuv420p -profile:v baseline -crf 30 -c:a aac -b:a 64k \
  -movflags +faststart -shortest Fixture/PN-Test.mp4
