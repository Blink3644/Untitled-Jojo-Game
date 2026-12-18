#!/usr/bin/env bash
# Lints every move the game has (tools/anim_lint.gd) and writes one report image per move.
#   tools/lint_all.sh                       # all moves, josuke on dio
#   tools/lint_all.sh moves="heavy knee" a=dio b=josuke jobs=2 to=/some/folder
# Output (default /mnt/project-files/art/previews/lint, else build/lint): per move
# <move>_lint.png (phone-sized report), <move>_lint.json, the clips and storyboard, and
# summary.txt with every finding. Takes about a minute per move on the cloud CPU; jobs=
# runs that many at once (default: half the CPUs).
set -uo pipefail
cd "$(dirname "$0")/.."
moves="jab1 jab2 jab3 heavy hamon_strike hamon_special dash_jab knee barrage barrage_finisher dash_barrage clash dash"
a=josuke b=dio to="" jobs=$(( $(nproc 2>/dev/null || echo 2) / 2 )) extra=()
for arg in "$@"; do
	case "$arg" in
		moves=*) moves="${arg#moves=}" ;;
		a=*) a="${arg#a=}" ;; b=*) b="${arg#b=}" ;;
		to=*) to="${arg#to=}" ;; jobs=*) jobs="${arg#jobs=}" ;;
		*) extra+=("$arg") ;;
	esac
done
[ "$jobs" -ge 1 ] || jobs=1
if [ -z "$to" ]; then
	if [ -d /mnt/project-files/art/previews ]; then to=/mnt/project-files/art/previews/lint; else to=build/lint; fi
fi
mkdir -p "$to"
# Import once up front, so parallel runs don't race on the class cache.
tools/clip.sh move=dash name=_warmup to="$(mktemp -d)" >/dev/null 2>&1 || true
run() {
	local m="$1"
	tools/clip.sh "move=$m" "a=$a" "b=$b" lint=1 "name=$m" "to=$to" "${extra[@]}" > "$to/$m.log" 2>&1 \
		&& echo "done: $m" || echo "FAILED: $m (see $to/$m.log)"
}
for m in $moves; do
	while [ "$(jobs -rp | wc -l)" -ge "$jobs" ]; do sleep 1; done
	run "$m" &
done
wait
{
	for m in $moves; do
		echo "== $m"
		grep -E "^\[lint\] (BAD|WARN|contact|[0-9]+ findings)" "$to/$m.log" | sed 's/^\[lint\] /  /'
	done
} > "$to/summary.txt"
cat "$to/summary.txt"
