#!/usr/bin/env bash
# scripts/protocol_check.sh (#223) on fixture diffs in a temp git repo: a sim or wire change without a
# Protocol.VERSION bump fails; with a bump, or with the PR opt-out, it passes.
set -euo pipefail
check="$(cd "$(dirname "$0")/.." && pwd)/scripts/protocol_check.sh"

scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
out="$scratch/out"
mkdir "$scratch/repo" && cd "$scratch/repo"
git init -q -b main
git config core.autocrlf false
git config user.email test@example.com
git config user.name test
mkdir -p src/sim src/net docs
echo 'const VERSION := 5' > src/net/protocol.gd
echo 'var speed := 1' > src/sim/world.gd
echo 'var q := 1' > src/net/mm_client.gd
echo doc > docs/a.md
git add -A && git commit -qm base

# case <name> <want: pass|fail> <opt-out> <edits...>: branch off main, apply edits, run the check.
case_() {
  local name="$1" want="$2" opt="$3"; shift 3
  git checkout -q -b "$name" main
  for edit in "$@"; do eval "$edit"; done
  git add -A && git commit -qm "$name"
  local got=pass
  PROTOCOL_OPT_OUT="$opt" "$check" main "$name" >"$out" 2>&1 || got=fail
  if [[ "$got" != "$want" ]]; then
    cat "$out"; echo "PROTOCOL CHECK TEST FAIL: $name: want $want, got $got" >&2; exit 1
  fi
  echo "ok $name ($want)"
}
bump='sed -i "s/:= 5/:= 6/" src/net/protocol.gd'
case_ docs_only pass false 'echo more >> docs/a.md'
case_ sim_no_bump fail false 'echo "var x := 2" >> src/sim/world.gd'
case_ sim_bump pass false 'echo "var x := 2" >> src/sim/world.gd' "$bump"
case_ sim_opt_out pass true 'echo "var x := 2" >> src/sim/world.gd'
case_ mm_no_bump fail false 'echo "var y := 2" >> src/net/mm_client.gd'
case_ protocol_no_bump fail false 'echo "# new field" >> src/net/protocol.gd'
case_ version_down fail false 'sed -i "s/:= 5/:= 4/" src/net/protocol.gd' 'echo "var x := 2" >> src/sim/world.gd'

# main moves on (sim change + bump) after a docs PR branched: the merge base keeps main's change out.
git checkout -q -b docs_behind main
echo more >> docs/a.md && git commit -qam docs
git checkout -q main
echo 'var z := 3' >> src/sim/world.gd && sed -i 's/:= 5/:= 6/' src/net/protocol.gd && git commit -qam main-moves
"$check" main docs_behind >"$out" 2>&1 ||
  { cat "$out"; echo "PROTOCOL CHECK TEST FAIL: docs_behind compared against main's tip, not the merge base" >&2; exit 1; }
echo "ok docs_behind (pass)"
echo "PROTOCOL CHECK TEST PASS"
