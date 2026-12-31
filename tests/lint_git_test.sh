#!/usr/bin/env bash
# lint.sh's git rules (3: size ratchet, 4: untracked .import, 5: LF) in a worktree made by Git for
# Windows, run under WSL (#960). Its .git file says `gitdir: D:/...`, which WSL git can't follow, so the
# rules used to pass without running. Runs the real lint.sh, size_check.sh and git_env.sh in a temp
# repo whose worktrees get a drive-letter gitdir (Z:/), with wslpath (Z:/x -> temp dir) and Godot
# stubbed. Planted bugs must fail there, a clean worktree and a plain checkout pass, and a gitdir that
# can't be translated fails loudly.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
s="$(mktemp -d)"
trap 'rm -rf "$s"' EXIT
unset GIT_DIR GIT_WORK_TREE   # a git hook exports these
mkdir "$s/bin"
printf '#!/bin/sh\necho "LINT PASS"\n' > "$s/bin/godot"
printf '#!/bin/sh\ncase "$2" in Z:/*) echo "%s/${2#Z:/}" ;; *) exit 1 ;; esac\n' "$s" > "$s/bin/wslpath"
chmod +x "$s/bin/godot" "$s/bin/wslpath"
export PATH="$s/bin:$PATH" GODOT="$s/bin/godot" SIZE_BASE=main

git init -q -b main "$s/repo" && cd "$s/repo"
git config core.autocrlf false && git config user.email test@example.com && git config user.name test
mkdir -p scripts src/game/art src/sim
cp "$root"/scripts/{lint,size_check,git_env}.sh scripts/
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
# expect <dir> <pass|fail> <text the output must contain>
expect() {
	local got=pass
	"$s/$1/scripts/lint.sh" > "$s/out" 2>&1 || got=fail
	if [ "$got" != "$2" ] || ! grep -qF -- "$3" "$s/out"; then
		cat "$s/out"; echo "LINT GIT TEST FAIL: $1: want $2 with '$3', got $got" >&2; exit 1
	fi
	echo "ok $1 ($2)"
}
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
echo "LINT GIT TEST PASS"
