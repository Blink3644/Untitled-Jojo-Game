#!/usr/bin/env bash
# One command for a move clip: full-speed and half-speed mp4 plus a storyboard PNG.
#   tools/clip.sh move=heavy a=josuke b=dio react=block name=heavy_vs_block
#   tools/clip.sh move=jabs,heavy react=hit to=/mnt/project-files/art/previews/combo
#   tools/clip.sh move=res://tools/clip_moves/grab.gd react=block name=grab
# Options for tools/clip.gd (move, a, b, react, hold, gap, fx, title) pass straight through;
# see the top of tools/clip.gd. This script also takes:
#   name=      file name prefix (default: the move list)
#   to=        output folder (default /mnt/project-files/art/previews/clips, else build/clips)
#   renderer=  compat (default, fast) | forward (Forward+ on lavapipe: glow/HDR FX, slower)
#   keep=1     keep the PNG frames (printed path)
#   lint=1     check every frame for broken poses (tools/anim_lint.gd) and also write
#              <name>_lint.png (phone-sized report) and <name>_lint.json. Flagged voxels
#              show as red cubes in the clip (lint_mark=0 turns them off).
# Runs in the cloud container or Git Bash on Windows (no xvfb needed there; a GPU renders
# faster). Needs: Godot 4.8 (GODOT=path, `godot` on PATH, or downloaded to ~/.cache), xvfb-run,
# ffmpeg, python3 + Pillow, and the character models in user://characters (copied from
# the project's models_anim_ready folder when missing).
set -euo pipefail
cd "$(dirname "$0")/.."

name="" to="" renderer="compat" keep=0 move="heavy" a="josuke" b="dio" lint=0 mark=""
pass=()
for arg in "$@"; do
	case "$arg" in
		name=*) name="${arg#name=}" ;;
		to=*) to="${arg#to=}" ;;
		renderer=*) renderer="${arg#renderer=}" ;;
		keep=*) keep="${arg#keep=}" ;;
		*=*)
			case "$arg" in move=*) move="${arg#move=}" ;; a=*) a="${arg#a=}" ;; b=*) b="${arg#b=}" ;;
				lint=*) lint="${arg#lint=}" ;; lint_mark=*) mark="${arg#lint_mark=}" ;; esac
			pass+=("$arg") ;;
		*) echo "clip.sh: arguments are key=value, got '$arg'" >&2; exit 2 ;;
	esac
done
[ -n "$name" ] || name="$(basename "${move//,/_}" .gd)"
if [ -z "$to" ]; then
	if [ -d /mnt/project-files/art/previews ]; then to=/mnt/project-files/art/previews/clips; else to=build/clips; fi
fi

# Godot.
godot="${GODOT:-$(command -v godot || true)}"
if [ -z "$godot" ]; then
	godot="$HOME/.cache/godot-4.8/Godot_v4.8-stable_linux.x86_64"
	if [ ! -x "$godot" ]; then
		echo "clip.sh: downloading Godot 4.8" >&2
		mkdir -p "$(dirname "$godot")"
		curl -sSL -o /tmp/godot48.zip https://github.com/godotengine/godot/releases/download/4.8-stable/Godot_v4.8-stable_linux.x86_64.zip
		unzip -qo /tmp/godot48.zip -d "$(dirname "$godot")"
	fi
fi

# Models: user://characters must hold both fighters (with parts, so they can be posed).
chars="$HOME/.local/share/godot/app_userdata/Untitled JoJo Game/characters"
src=/mnt/project-files/art/models_anim_ready/characters_unzipped
for id in "$a" "$b"; do
	if [ ! -f "$chars/$id.vox" ] && [ -f "$src/$id.vox" ]; then
		mkdir -p "$chars"
		cp -r "$src/$id".* "$src/${id}"_* "$chars/" 2>/dev/null || true
	fi
	[ -f "$chars/$id.vox" ] || echo "clip.sh: warning: no model '$id' in $chars (it will fall back)" >&2
done

# Import when the checkout is new or a script changed since (new class names, e.g. after
# pulling main), else the class cache is stale and autoloads fail to parse.
cache=.godot/global_script_class_cache.cfg
if [ ! -f "$cache" ] || [ -n "$(find . -name '*.gd' -newer "$cache" -not -path './.godot/*' -print -quit)" ]; then
	"$godot" --headless --import >/dev/null 2>&1 || true
	touch "$cache"
fi

[ "$lint" = "1" ] && [ -z "$mark" ] && pass+=("lint_mark=1")
frames="$(mktemp -d)"
# Movie Maker records at the project window size (1280x720) whatever --resolution says.
args=(--fixed-fps 60 --write-movie "$frames/f.png")
if [ "$renderer" = "forward" ]; then
	[ -f /opt/lavapipe/lvp_icd.json ] && export VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json
	args=(--rendering-method forward_plus "${args[@]}")
else
	args=(--rendering-method gl_compatibility "${args[@]}")
fi
xvfb=(); command -v xvfb-run >/dev/null && xvfb=(xvfb-run -a -s "-screen 0 1280x720x24")
"${xvfb[@]}" "$godot" "${args[@]}" --script res://tools/clip.gd -- "${pass[@]}" "out=$frames" \
	> "$frames/godot.log" 2>&1 || { tail -30 "$frames/godot.log" >&2; exit 1; }
if [ ! -f "$frames/clip.json" ]; then
	grep -E "ERROR|SCRIPT" "$frames/godot.log" | head -20 >&2
	echo "clip.sh: the recorder didn't finish (log: $frames/godot.log)" >&2
	exit 1
fi
grep -E "^(SCRIPT )?ERROR" "$frames/godot.log" | sort -u | head -5 >&2 || true
# Where each hit really landed against its hit_zones tag (the contact-point check, CLAUDE.md).
grep "^\[contact\]" "$frames/godot.log" >&2 || true
python3 tools/clip.py "$frames" "$to" "$name"
if [ "$lint" = "1" ]; then
	grep "^\[lint\]" "$frames/godot.log" >&2 || true
	python3 tools/anim_report.py "$frames" "$to" "$name"
fi
if [ "$keep" = "1" ]; then echo "frames: $frames"; else rm -rf "$frames"; fi
