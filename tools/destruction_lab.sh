#!/usr/bin/env bash
# Destruction lab clip in one command: renders the column collapse (Forward+) at a
# fixed 30 fps and turns it into <out>/collapse.mp4, plus <out>/perf.json.
# Frame times in a recorded run measure the recorder, not the game: for real numbers
# run tools/destruction_lab.gd without --record on a machine with a GPU.
#   tools/destruction_lab.sh [out_dir] [extra lab args, e.g. --fighter=josuke]
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="$(realpath -m "${1:-/tmp/destruction_lab}")"
shift || true
rm -rf "$OUT/frames"
mkdir -p "$OUT"
RUN=(godot --rendering-method forward_plus --resolution 1280x720 --fixed-fps 30
	--script res://tools/destruction_lab.gd -- --out="$OUT" --record "$@")
if [ -z "${DISPLAY:-}" ]; then
	[ -f /opt/lavapipe/lvp_icd.json ] && export VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json
	xvfb-run -a -s "-screen 0 1280x720x24" "${RUN[@]}" 2>&1 | grep -E "^\[lab\]|SCRIPT ERROR" | head -20 || true
else
	"${RUN[@]}" 2>&1 | grep -E "^\[lab\]|SCRIPT ERROR" | head -20 || true
fi
ffmpeg -y -loglevel error -framerate 30 -i "$OUT/frames/f%05d.jpg" -c:v libx264 -pix_fmt yuv420p -crf 20 "$OUT/collapse.mp4"
echo "clip: $OUT/collapse.mp4"
echo "perf: $OUT/perf.json"
