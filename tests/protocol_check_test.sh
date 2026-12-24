#!/usr/bin/env bash
# scripts/protocol_check.sh (#223) on fixture diffs in a temp git repo: a sim or wire change without a
# Protocol.VERSION bump fails; with a bump, or with the PR opt-out, it passes. A bump to a number main
# already took since the branch point fails too (#886).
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

# branch_ <name> <edits...>: branch off main, apply edits, commit.
branch_() {
  local name="$1"; shift
  git checkout -q -b "$name" main
  for edit in "$@"; do eval "$edit"; done
  git add -A && git commit -qm "$name"
}
# expect <name> <want: pass|fail> [opt-out]: run the check on branch <name> against main.
expect() {
  local name="$1" want="$2" got=pass
  PROTOCOL_OPT_OUT="${3:-false}" "$check" main "$name" >"$out" 2>&1 || got=fail
  if [[ "$got" != "$want" ]]; then
    cat "$out"; echo "PROTOCOL CHECK TEST FAIL: $name: want $want, got $got" >&2; exit 1
  fi
  echo "ok $name ($want)"
}
# case_ <name> <want> <opt-out> <edits...>
case_() { local name="$1" want="$2" opt="$3"; shift 3; branch_ "$name" "$@"; expect "$name" "$want" "$opt"; }
bump='sed -i "s/:= 5/:= 6/" src/net/protocol.gd'
case_ docs_only pass false 'echo more >> docs/a.md'
case_ sim_no_bump fail false 'echo "var x := 2" >> src/sim/world.gd'
case_ sim_bump pass false 'echo "var x := 2" >> src/sim/world.gd' "$bump"
case_ sim_opt_out pass true 'echo "var x := 2" >> src/sim/world.gd'
case_ mm_no_bump fail false 'echo "var y := 2" >> src/net/mm_client.gd'
case_ protocol_no_bump fail false 'echo "# new field" >> src/net/protocol.gd'
case_ version_down fail false 'sed -i "s/:= 5/:= 4/" src/net/protocol.gd' 'echo "var x := 2" >> src/sim/world.gd'

# These branch at 5, then main moves on (sim change + bump 5 -> 6):
# - docs_behind: the merge base keeps main's change out, so a docs PR still passes.
# - race_same: a wire PR that also picked 6 fails. git merges the identical VERSION edit without a
#   conflict, so nothing else would stop two wire changes shipping under one number (#886).
# - race_rebumped: the same PR re-bumped past main's tip passes.
sim='echo "var x := 2" >> src/sim/world.gd'
branch_ docs_behind 'echo more >> docs/a.md'
branch_ race_same "$sim" "$bump"
branch_ race_rebumped "$sim" 'sed -i "s/:= 5/:= 7/" src/net/protocol.gd'
git checkout -q main
echo 'var z := 3' >> src/sim/world.gd && sed -i 's/:= 5/:= 6/' src/net/protocol.gd && git commit -qam main-moves
expect docs_behind pass
expect race_same fail
expect race_rebumped pass
echo "PROTOCOL CHECK TEST PASS"
