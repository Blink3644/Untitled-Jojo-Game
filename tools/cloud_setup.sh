#!/usr/bin/env bash
# One-time setup for a cloud session, safe to re-run (every step skips when done).
#   tools/cloud_setup.sh [a=josuke b=dio ...]   extra ids = fighters to stage (default josuke dio)
# Prints `export GODOT=...` so you can: eval "$(tools/cloud_setup.sh)"
# Does: finds or downloads Godot 4.8 (cached in the shared project folder so later sessions
# skip the download), stages character models into user://characters, imports the project
# once, and checks xvfb-run, ffmpeg and Pillow. Messages go to stderr.
set -euo pipefail
cd "$(dirname "$0")/.."
log() { echo "cloud_setup: $*" >&2; }

ids=(josuke dio); shoulderfix=0
for arg in "$@"; do case "$arg" in a=*|b=*|id=*) ids+=("${arg#*=}") ;; shoulderfix=1) shoulderfix=1 ;; esac; done

# Godot: PATH or GODOT, else a local copy in ~/.cache. The shared project folder keeps one
# downloaded copy so later sessions skip the download, but it drops the exec bit, so the
# binary is copied to ~/.cache and made executable there.
godot="${GODOT:-$(command -v godot || true)}"
if [ -z "$godot" ]; then
	bin=Godot_v4.8-stable_linux.x86_64
	local_dir="$HOME/.cache/godot-4.8"; shared=/mnt/project-files/cache/godot-4.8
	godot="$local_dir/$bin"
	if [ ! -x "$godot" ]; then
		mkdir -p "$local_dir"
		if [ -f "$shared/$bin" ]; then
			cp "$shared/$bin" "$godot"
		else
			log "downloading Godot 4.8"
			tmp="$(mktemp -d)"
			curl -sSL -o "$tmp/g.zip" "https://github.com/godotengine/godot/releases/download/4.8-stable/$bin.zip"
			unzip -qo "$tmp/g.zip" -d "$local_dir"; rm -rf "$tmp"
			mkdir -p "$shared" 2>/dev/null && cp "$godot" "$shared/$bin" 2>/dev/null || true
		fi
		chmod +x "$godot"
	fi
fi
[ -x "$godot" ] || { log "no usable Godot at $godot"; exit 1; }

# Character models (never committed). Cached in the shared folder (josuke, dio incl. ankle-fix
# feet, from Elijah's PC `Jojo Game\converted\`); copied to user:// once per session.
chars="$HOME/.local/share/godot/app_userdata/Untitled JoJo Game/characters"
# Two cached packs: characters_unzipped = before the shoulder fix (what main has until PR 56
# merges); characters_shoulderfix = same plus PR 56's arm parts (arms pivot at the real
# shoulder). Pass shoulderfix=1 to use it, and make it the default (and drop the old pack)
# once PR 56 is merged. An existing staged model is only replaced when the pack changes.
pack=characters_unzipped; [ "$shoulderfix" = 1 ] && pack=characters_shoulderfix
src=/mnt/project-files/art/models_anim_ready/$pack
[ "$(cat "$chars/.pack" 2>/dev/null)" != "$pack" ] && rm -rf "$chars"
for id in "${ids[@]}"; do
	if [ ! -f "$chars/$id.vox" ] && [ -f "$src/$id.vox" ]; then
		mkdir -p "$chars"; cp -r "$src/$id".* "$src/${id}"_* "$chars/" 2>/dev/null || true
	fi
	mkdir -p "$chars"; echo "$pack" > "$chars/.pack"
	[ -f "$chars/$id.vox" ] || log "warning: no model '$id' (looked in $src)"
done

# Import once (new checkout or a changed script), so the class cache is fresh.
cache=.godot/global_script_class_cache.cfg
if [ ! -f "$cache" ] || [ -n "$(find . -name '*.gd' -newer "$cache" -not -path './.godot/*' -print -quit)" ]; then
	log "importing project"
	"$godot" --headless --import >/dev/null 2>&1 || true
	mkdir -p .godot; touch "$cache"
fi

for tool in xvfb-run ffmpeg python3; do command -v "$tool" >/dev/null || log "missing tool: $tool (apt-get install -y xvfb ffmpeg)"; done
python3 -c "import PIL" 2>/dev/null || log "missing Pillow (pip install pillow)"
log "ready: $godot"
echo "export GODOT=\"$godot\""
