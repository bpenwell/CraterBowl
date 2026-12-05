#!/usr/bin/env bash
# Render visual cases twice from this tree and fail if any capture differs (#320, #124 part 3).
#   ./scripts/repro_check.sh                    # the whole suite (CI: nightly, in shards)
#   ./scripts/repro_check.sh kick_meter dash    # just these cases (CI: the ones a PR adds or edits)
# The two renders run one after the other: rendering both at once on llvmpipe adds noise (#123).
# tools/repro_diff.gd pairs the captures and prints `REPRO n/m under 0.1%`.
# REPRO_OUTPUT=/abs/dir keeps a/ and b/ (the renders) and heatmap/ (changed pixels in magenta).
# VISUAL_SHARD and VISUAL_FREEZE (on by default) pass through to visual_test.sh. Linux/WSL only.
set -euo pipefail
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
out="$(realpath -m "${REPRO_OUTPUT:-$(mktemp -d)}")"
for run in a b; do
  VISUAL_OUTPUT="$out/$run" ./scripts/visual_test.sh "$@"
done
"$GODOT" --headless --path . -s res://tools/repro_diff.gd -- \
    --a="$out/a" --b="$out/b" --heatmap="$out/heatmap" || {
  echo "REPRO FAIL: a capture above differs between two renders of the same tree. The heatmap" \
       "shows where; make the case repeat (docs/TESTING.md, \"Captures are regression baselines\")." >&2
  exit 1
}
