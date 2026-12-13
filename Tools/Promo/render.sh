#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p .build
sips -s format png ../../App/Resources/AppIcon.icns --out .build/icon.png
python3 sleeves.py
bash capture.sh
python3 score.py
python3 film.py --proof
python3 film.py
ffmpeg -v error -xerror -i ../../output/promo/lhqs-music.mp4 -f null -

