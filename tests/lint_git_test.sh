#!/usr/bin/env bash
# lint.sh's git rules (3: size ratchet, 4: untracked .import, 5: LF) in a worktree made by Git for
# Windows, run under WSL (#960). Its .git file says `gitdir: D:/...`, which WSL git can't follow, so the
# rules used to pass without running. Runs the real lint.sh, size_check.sh and git_env.sh in a temp
# repo whose worktrees get a drive-letter gitdir (Z:/), with wslpath (Z:/x -> temp dir) and Godot
# stubbed. Planted bugs must fail there, a clean worktree and a plain checkout pass, and a gitdir that
# can't be translated fails loudly.
# The other scripts that read git get the same worktrees (#990): before_after.sh (xvfb-run stubbed too)
# resolves the base ref, builds and removes its base worktree, and never hands git_env's GIT_DIR to the
# base side; pr_evidence.sh pushes to a local bare remote; protocol_check.sh runs. Where git can't read
# the checkout, each says so instead of blaming the ref or the remote.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
s="$(mktemp -d)"
trap 'rm -rf "$s"' EXIT
unset GIT_DIR GIT_WORK_TREE   # a git hook exports these
mkdir "$s/bin"
printf '#!/bin/sh\necho "LINT PASS"\n' > "$s/bin/godot"
printf '#!/bin/sh\ncase "$2" in Z:/*) echo "%s/${2#Z:/}" ;; *) exit 1 ;; esac\n' "$s" > "$s/bin/wslpath"
# xvfb-run logs the GIT_DIR each before_after.sh side renders with (base side first) and reports a capture.
printf '#!/bin/sh\necho "${GIT_DIR:-none}" >> "%s/xvfb.log"\necho "VISUAL OK capture"\n' "$s" > "$s/bin/xvfb-run"
chmod +x "$s/bin/godot" "$s/bin/wslpath" "$s/bin/xvfb-run"
mkdir "$s/tmp" && git init -q --bare "$s/hub.git"
export PATH="$s/bin:$PATH" GODOT="$s/bin/godot" SIZE_BASE=main TMPDIR="$s/tmp" REPO=test/test

git init -q -b main "$s/repo" && cd "$s/repo"
git config core.autocrlf false && git config user.email test@example.com && git config user.name test
git remote add origin "$s/hub.git"
mkdir -p scripts src/game/art src/sim tools
cp "$root"/scripts/{lint,size_check,git_env,before_after,tick_rate,pr_evidence,protocol_check}.sh scripts/
echo 'common/physics_ticks_per_second=60' > project.godot
touch tools/menu_capture.gd
echo 'src/big.gd 3' > scripts/size_budget.txt
printf '1\n2\n3\n' > src/big.gd   # at its budget on main
touch src/game/player.gd src/game/art/athlete_dress.gd src/sim/world.gd
echo '* text=auto eol=lf' > .gitattributes
git add -A && git commit -qm base

# wt <name> <edits...>: a worktree off main with the edits made, then its .git written the way Git for Windows writes it.
wt() {
	local name=$1; shift
	git worktree add "$s/$name" -b "$name" main >/dev/null 2>&1
	(cd "$s/$name" && for e in "$@"; do eval "$e"; done)
	echo "gitdir: Z:/repo/.git/worktrees/$name" > "$s/$name/.git"
}
# expect <dir> <pass|fail> <text the output must contain> [command, run in <dir>; default lint]
expect() {
	local dir=$1 want=$2 text=$3 got=pass; shift 3
	(cd "$s/$dir" && "${@:-scripts/lint.sh}") > "$s/out" 2>&1 || got=fail
	if [ "$got" != "$want" ] || ! grep -qF -- "$text" "$s/out"; then
		cat "$s/out"; echo "LINT GIT TEST FAIL: $dir ${*:-lint}: want $want with '$text', got $got" >&2; exit 1
	fi
	echo "ok $dir ${*:-lint} ($want)"
}
# ba [ref]: before_after.sh menu against ref (default main). The base side must render without
# git_env's GIT_DIR (it would point at this tree), and the base worktree must be gone afterwards.
ba() {
	: > "$s/xvfb.log"
	scripts/before_after.sh --base="${1:-main}" --out="$s/ba" menu || return
	[ "$(head -n1 "$s/xvfb.log")" = none ] || { echo "base side rendered with GIT_DIR=$(head -n1 "$s/xvfb.log")"; return 1; }
	! git -C "$s/repo" worktree list | grep -q crater-ba || { echo "base worktree left behind"; return 1; }
}
mkdir -p "$s/ev/after" && echo png > "$s/ev/after/a.png"
wt clean
wt import 'touch planted.png.import'
wt grow 'echo 4 >> src/big.gd'
wt crlf 'printf "a\r\n" > crlf.txt' 'echo "crlf.txt -text" >> .gitattributes' 'git add crlf.txt .gitattributes'
wt nodrive && echo 'gitdir: Y:/nowhere' > "$s/nodrive/.git"   # the wslpath stub knows no Y:
expect repo pass "LINT RULES PASS"
expect clean pass "LINT RULES PASS"
expect import fail "LINT FAIL: commit these .import files"
expect grow fail "SIZE FAIL: src/big.gd grew from 3 to 4 lines"
expect crlf fail "LINT FAIL: text files need LF"
expect nodrive fail "LINT FAIL: git can't read this checkout"
expect repo pass "BEFORE/AFTER OK" ba
expect clean pass "BEFORE/AFTER OK" ba
expect clean fail "unknown base ref: nope" ba nope   # a readable checkout still names a bad ref
expect nodrive fail "BEFORE/AFTER FAIL: git can't read this checkout" ba
expect clean pass "EVIDENCE OK" scripts/pr_evidence.sh 1 "$s/ev"
expect nodrive fail "EVIDENCE FAIL: git can't read this checkout" scripts/pr_evidence.sh 1 "$s/ev"
expect clean pass "PROTOCOL CHECK PASS" scripts/protocol_check.sh main
expect nodrive fail "PROTOCOL CHECK FAIL: git can't read this checkout" scripts/protocol_check.sh main
echo "LINT GIT TEST PASS"
