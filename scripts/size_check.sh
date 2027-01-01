#!/usr/bin/env bash
# File-size ratchet for src/**/*.gd (see scripts/size_budget.txt). No Godot needed.
# New files over MAX_LINES fail. A budgeted file past its budget fails if it grew since the merge
# base with SIZE_BASE (default origin/main, #704), else only warns; SIZE_STRICT=1 always fails it.
# ponytail: no base ref (a shallow checkout) = warn only; CI's check job fetches full history (#719).
set -uo pipefail
cd "$(dirname "$0")/.."
MAX_LINES="${MAX_LINES:-500}"
BUDGET="${SIZE_BUDGET:-scripts/size_budget.txt}"
fail=0
. scripts/git_env.sh   # git under WSL in a Git for Windows worktree (#960)
git_env "SIZE FAIL" || fail=1
base=$(git merge-base "${SIZE_BASE:-origin/main}" HEAD 2>/dev/null || true)
while IFS= read -r f; do
	n=$(wc -l < "$f" | tr -d ' ')
	b=$(awk -v f="$f" '$1 == f { print $2 }' "$BUDGET")
	if [ -n "$b" ]; then
		if [ "$n" -gt "$b" ]; then
			was=""
			[ -n "$base" ] && was=$(git show "$base:$f" 2>/dev/null | wc -l | tr -d ' ')
			if [ -n "$was" ] && [ "$n" -gt "$was" ]; then
				echo "SIZE FAIL: $f grew from $was to $n lines while over its budget $b. Put new behavior in its own file (AGENTS.md \"Where new code goes\")"; fail=1
			elif [ "${SIZE_STRICT:-0}" = "1" ]; then
				echo "SIZE FAIL: $f is $n lines, budget $b"; fail=1
			else
				echo "SIZE WARN: $f is $n lines, budget $b. Put new behavior in its own file (AGENTS.md \"Where new code goes\")"
			fi
		fi
	elif [ "$n" -gt "$MAX_LINES" ]; then
		echo "SIZE FAIL: $f is $n lines (max $MAX_LINES). Split it by responsibility (AGENTS.md \"Where new code goes\")"; fail=1
	fi
done < <(find src -name '*.gd' | sort)
[ $fail -eq 0 ] && echo "SIZE PASS"
exit $fail
