#!/usr/bin/env bash
# Destruction lab clip in one command: renders the voxel bay being hit and collapsing
# (Forward+) at a fixed 30 fps into <out>/collapse.mp4, a 3x2 contact sheet
# <out>/sheet.jpg and <out>/perf.json (with the host/client voxel match check).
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
	xvfb-run -a -s "-screen 0 1280x720x24" "${RUN[@]}" > "$OUT/lab.log" 2>&1 || true
else
	"${RUN[@]}" > "$OUT/lab.log" 2>&1 || true
fi
# Full log (every command's stats) stays in lab.log; show the build line and errors.
grep -E "^\[lab\] bay|SCRIPT ERROR" "$OUT/lab.log" | tail -20 || true
ffmpeg -y -loglevel error -framerate 30 -i "$OUT/frames/f%05d.jpg" -c:v libx264 -pix_fmt yuv420p -crf 20 "$OUT/collapse.mp4"
N=$(ls "$OUT/frames" | wc -l)
ffmpeg -y -loglevel error -framerate 30 -i "$OUT/frames/f%05d.jpg" -vf "select=not(mod(n\,$(( N / 6 > 0 ? N / 6 : 1 )))),scale=640:-1,tile=3x2" -frames:v 1 "$OUT/sheet.jpg"
echo "clip: $OUT/collapse.mp4"
echo "sheet: $OUT/sheet.jpg"
echo "perf: $OUT/perf.json"
echo "log: $OUT/lab.log"
