#!/usr/bin/env bash
# Mocap review set for one library clip: retarget it, film the mocap skeleton beside the
# voxel character playing the track, and write <name>_full_speed.mp4, <name>_half_speed.mp4
# and <name>_storyboard.png.
#   tools/mocap/view.sh front_kick_135_04
#   tools/mocap/view.sh front_kick_135_04 move=front_kick cam=front model=dio
# Options: move= (play on that move's frame data), cam=side|front|three_quarter, model=,
# overlay=0|1, to= (output folder, default /mnt/project-files/art/previews/mocap, else
# build/mocap/clips), name= (file prefix, default the clip name), skip_retarget=1.
# Needs what tools/clip.sh needs (Godot 4.8, xvfb-run, ffmpeg, python3 + numpy + Pillow,
# the character pack in user://characters).
set -euo pipefail
cd "$(dirname "$0")/../.."
clip="${1:?usage: tools/mocap/view.sh <library clip> [key=value ...]}"
shift
name="" to="" skip=0 model="josuke"
pass=()
for arg in "$@"; do
	case "$arg" in
		name=*) name="${arg#name=}" ;;
		to=*) to="${arg#to=}" ;;
		skip_retarget=*) skip="${arg#skip_retarget=}" ;;
		model=*) model="${arg#model=}"; pass+=("$arg") ;;
		*=*) pass+=("$arg") ;;
		*) echo "view.sh: arguments are key=value, got '$arg'" >&2; exit 2 ;;
	esac
done
[ -n "$name" ] || name="$clip"
if [ -z "$to" ]; then
	if [ -d /mnt/project-files/art/previews ]; then to=/mnt/project-files/art/previews/mocap; else to=build/mocap/clips; fi
fi
[ "$skip" = "1" ] || python3 tools/mocap/retarget.py "$clip"

godot="${GODOT:-$(command -v godot || true)}"
[ -n "$godot" ] || godot="$HOME/.cache/godot-4.8/Godot_v4.8-stable_linux.x86_64"
[ -x "$godot" ] || { echo "view.sh: no Godot (set GODOT=, or run tools/clip.sh once to download it)" >&2; exit 1; }
chars="$HOME/.local/share/godot/app_userdata/Untitled JoJo Game/characters"
[ -f "$chars/$model.vox" ] || echo "view.sh: warning: no model '$model' in $chars" >&2

cache=.godot/global_script_class_cache.cfg
if [ ! -f "$cache" ] || [ -n "$(find . -name '*.gd' -newer "$cache" -not -path './.godot/*' -print -quit)" ]; then
	"$godot" --headless --import >/dev/null 2>&1 || true
	touch "$cache"
fi
frames="$(mktemp -d)"
xvfb=(); command -v xvfb-run >/dev/null && xvfb=(xvfb-run -a -s "-screen 0 1280x720x24")
"${xvfb[@]}" "$godot" --rendering-method gl_compatibility --fixed-fps 60 --write-movie "$frames/f.png" \
	--script res://tools/mocap/view.gd -- "track=res://data/animation/mocap/$clip.tres" \
	"view=$PWD/build/mocap/$clip.view.json" "out=$frames" "${pass[@]}" < /dev/null > "$frames/godot.log" 2>&1 \
	|| { tail -30 "$frames/godot.log" >&2; exit 1; }
[ -f "$frames/clip.json" ] || { grep -E "ERROR|SCRIPT" "$frames/godot.log" | head -20 >&2; exit 1; }
grep -E "^(SCRIPT )?ERROR" "$frames/godot.log" | sort -u | head -5 >&2 || true
grep "^\[fit\]" "$frames/godot.log" >&2 || true
python3 tools/clip.py "$frames" "$to" "$name"
rm -rf "$frames"
