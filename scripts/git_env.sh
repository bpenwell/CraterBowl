# Sourced from the repo root by lint.sh, size_check.sh (#960), before_after.sh, pr_evidence.sh and
# protocol_check.sh (#990): every script that reads git.
# A worktree made by Git for Windows has a .git file saying `gitdir: D:/...`. Git under WSL can't
# follow that, so every git call failed: lint's git rules passed without checking anything, and
# before_after.sh blamed the base ref (`unknown base ref: origin/main`).
# git_env points git at the wslpath translation through GIT_DIR/GIT_WORK_TREE instead. It never edits
# the .git file: Windows git and other sessions share it. A checkout git can already read (CI) is
# left alone.
# git_env <prefix>: returns 0 once git can read the checkout; otherwise prints "<prefix>: ..." and
# returns 1, so the caller fails on the real cause instead of passing or blaming something else.
git_env() {
	git rev-parse --git-dir >/dev/null 2>&1 && return 0
	local dir=""
	[ -f .git ] && dir=$(< .git)
	dir=${dir#gitdir: }; dir=${dir%$'\r'}
	case $dir in [A-Za-z]:[/\\]*)
		dir=$(wslpath -u "$dir" 2>/dev/null) && [ -d "$dir" ] && export GIT_DIR="$dir" GIT_WORK_TREE="$PWD" ;;
	esac
	git rev-parse --git-dir >/dev/null 2>&1 && return 0
	echo "$1: git can't read this checkout (#960): $(git rev-parse --git-dir 2>&1 | head -n1)"
	return 1
}
