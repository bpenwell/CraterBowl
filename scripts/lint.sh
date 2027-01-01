#!/usr/bin/env bash
# Static checks: every script compiles + perf anti-pattern rules. ~5s. Exit non-zero on failure.
set -uo pipefail
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
# Hang guards (#780): measured 16 s total, so the caps are generous. Override with LINT_TIMEOUT (seconds).
LINT_TIMEOUT="${LINT_TIMEOUT:-300}"
timeout -k 30 "$LINT_TIMEOUT" "$GODOT" --headless --path . --import >/dev/null 2>&1
rc=$?; { [ $rc -eq 124 ] || [ $rc -eq 137 ]; } && { echo "LINT FAIL: import timed out after ${LINT_TIMEOUT}s (godot --import hung)"; exit 1; }
out=$(timeout -k 30 "$LINT_TIMEOUT" "$GODOT" --headless --path . -s res://tools/lint.gd 2>&1)
rc=$?
if [ $rc -eq 124 ] || [ $rc -eq 137 ]; then   # 137: -k killed a Godot that ignored TERM
  echo "$out" > .lint-output.log
  echo "LINT FAIL: tools/lint.gd timed out after ${LINT_TIMEOUT}s (log: .lint-output.log)"; exit 1
fi
echo "$out" | grep -E "^LINT|SCRIPT ERROR|Parse Error"
fail=0
echo "$out" | grep -q "^LINT PASS" || fail=1
# Perf rule 1: per-entity view code (instantiated once per athlete) takes primitive meshes from
# src/game/render_cache.gd: shared + low-poly. Godot's SphereMesh default alone is ~4k triangles.
# One-off builders (field, stadium, presentation) may create meshes; the scene budget
# (tests/render_budget.gd) still caps the total.
hits=$(grep -nE "(SphereMesh|CapsuleMesh|BoxMesh|CylinderMesh|TorusMesh|PlaneMesh|PrismMesh|QuadMesh)\.new\(\)" src/game/player.gd src/game/art/athlete_dress.gd || true)
if [ -n "$hits" ]; then echo "$hits"; echo "LINT FAIL: create meshes/materials via RenderCache (docs/optimization/README.md#rendering)"; fail=1; fi
# Perf rule 2: the sim stays engine-free (no nodes/scenes/rendering) so it is testable, deterministic and server-safe.
hits=$(grep -nE "extends Node|get_tree\(\)|RenderingServer|Input\.|OS\.get_ticks|Time\.get_ticks|randf\(|randi\(" src/sim/*.gd || true)
if [ -n "$hits" ]; then echo "$hits"; echo "LINT FAIL: src/sim must be pure RefCounted, deterministic, no engine/time/random calls"; fail=1; fi
# Rules 3-5 read git. Under WSL a Git for Windows worktree needs scripts/git_env.sh; if git still
# can't read the checkout, fail rather than pass rules that never ran (#960).
. scripts/git_env.sh
git_env "LINT FAIL" || fail=1
# Rule 3: file-size ratchet. Big shared files are where merge conflicts come from (scripts/size_budget.txt).
bash scripts/size_check.sh || fail=1
# Rule 4: .import files are committed (#260). The --import above writes one for every asset, so an
# untracked one is a new asset whose import settings would silently reset on other machines.
hits=$(git ls-files --others --exclude-standard -- '*.import' 2>/dev/null || true)
if [ -n "$hits" ]; then echo "$hits"; echo "LINT FAIL: commit these .import files with their assets (#260)"; fail=1; fi
# Rule 5: text checks out LF whatever the client's core.autocrlf (#511, #545). CRLF scripts break bash
# in WSL, and CRLF .import files show as modified after every Godot import (Godot writes LF).
hits=$(git ls-files --eol 2>/dev/null | grep -v '^i/-text' | grep -vE '^i/(lf|none) .*eol=lf' || true)
if [ -n "$hits" ]; then echo "$hits"; echo "LINT FAIL: text files need LF in git and eol=lf from .gitattributes (binaries: mark them binary there)"; fail=1; fi
[ $fail -eq 0 ] && echo "LINT RULES PASS"
exit $fail
