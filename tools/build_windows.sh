#!/usr/bin/env bash
# Builds a Windows playtest zip: build/StandGame-<commit>.zip
# Usage: tools/build_windows.sh [--godot PATH] [--pack DIR] [--no-pack] [--version TAG]
#   --version  release tag to write to version.txt (only for published releases; enables auto-update)
#   --godot  Godot 4.8 binary (default: $GODOT, then "godot" on PATH)
#   --pack   local character pack folder to bundle (default: ./character_pack if it exists)
# Needs the 4.8 export templates installed (Editor > Manage Export Templates, or see docs/playtest-builds.md).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GODOT="${GODOT:-godot}"
PACK=""
USE_PACK=1
VERSION=""
while [[ $# -gt 0 ]]; do
	case "$1" in
		--godot) GODOT="$2"; shift 2 ;;
		--pack) PACK="$2"; shift 2 ;;
		--no-pack) USE_PACK=0; shift ;;
		--version) VERSION="$2"; shift 2 ;;
		*) echo "Unknown option: $1" >&2; exit 2 ;;
	esac
done
if [[ -z "$PACK" && -d "$ROOT/character_pack" ]]; then PACK="$ROOT/character_pack"; fi
if [[ -d "$ROOT/character_pack" ]]; then touch "$ROOT/character_pack/.gdignore"; fi  # editor must not import the pack

COMMIT="$(git -C "$ROOT" describe --always --dirty 2>/dev/null || echo local)"
OUT="$ROOT/build/StandGame"
ZIP="$ROOT/build/StandGame-$COMMIT.zip"

mkdir -p "$ROOT/build"
touch "$ROOT/build/.gdignore"   # keep Godot from scanning build output
rm -rf "$OUT" && mkdir -p "$OUT"

echo "== Importing project"
"$GODOT" --headless --path "$ROOT" --import
echo "== Running tests"
# A script that fails to compile can still end in "0 failed" (Godot retries the load once
# the autoloads exist), so any SCRIPT ERROR stops the build too.
TEST_LOG="$(mktemp)"
"$GODOT" --headless --path "$ROOT" --script res://tests/run_tests.gd 2>&1 | tee "$TEST_LOG"
if grep -q "SCRIPT ERROR" "$TEST_LOG"; then
  echo "A script failed to compile while running the tests (see SCRIPT ERROR above)" >&2
  exit 1
fi
echo "== Baking the network fingerprint"
"$GODOT" --headless --path "$ROOT" --script res://tools/write_net_fingerprint.gd
echo "== Exporting Windows build"
"$GODOT" --headless --path "$ROOT" --export-release "Windows Desktop" "$OUT/StandGame.exe"
[[ -f "$OUT/StandGame.exe" ]] || { echo "Export failed: no StandGame.exe" >&2; exit 1; }

echo "== Writing the What's new changelog"
"$GODOT" --headless --path "$ROOT" --script res://tools/make_changelog.gd -- \
	--out="$OUT/changelog.json" --notes="$ROOT/build/release_notes.md" ${VERSION:+--version="$VERSION"}

if [[ "$USE_PACK" == 1 && -n "$PACK" ]]; then
	[[ -d "$PACK" ]] || { echo "Character pack not found: $PACK" >&2; exit 1; }
	[[ -f "$PACK/CREDITS.md" ]] || { echo "The character pack needs a CREDITS.md listing each model's author and license (CC-BY requires credit)." >&2; exit 1; }
	echo "== Bundling character pack from $PACK"
	mkdir -p "$OUT/character_pack"
	cp -R "$PACK"/. "$OUT/character_pack/"
	rm -f "$OUT/character_pack/.gdignore"
fi

cp "$ROOT/tools/playtest_readme.txt" "$OUT/HOW TO PLAY.txt"
cp "$ROOT/tools/safe_mode.bat" "$OUT/Safe Mode.bat"
if [[ -f "$ROOT/crash_report.cfg" ]]; then cp "$ROOT/crash_report.cfg" "$OUT/crash_report.cfg"; echo "== Crash reports go to the webhook in crash_report.cfg"; fi
echo "${VERSION:-$COMMIT}" > "$OUT/version.txt"

rm -f "$ZIP"
( cd "$ROOT/build" && if command -v zip >/dev/null; then zip -qr "$ZIP" StandGame; else python3 -c "import shutil,sys; shutil.make_archive(sys.argv[1][:-4], 'zip', '.', 'StandGame')" "$ZIP"; fi )
echo "== Done: $ZIP"
