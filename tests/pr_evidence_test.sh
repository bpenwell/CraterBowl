#!/usr/bin/env bash
# pr_evidence.sh must publish to EVIDENCE_REMOTE, link that remote's repo, and fail loudly when
# the push is rejected (#256). Offline: github.com URLs are rewritten to local bare repos with
# url.<base>.insteadOf, and "gh" is stubbed out, so nothing reaches GitHub.
set -euo pipefail
cd "$(dirname "$0")/.."
unset REPO EVIDENCE_REMOTE

scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
fail() { echo "PR EVIDENCE TEST FAIL: $*" >&2; exit 1; }

# Clone stand-in with the script under test, a 1x1 PNG pair and a caption.
work="$scratch/work"
mkdir -p "$work/scripts" "$scratch/bin" "$scratch/out/before" "$scratch/out/after"
cp scripts/pr_evidence.sh scripts/git_env.sh "$work/scripts/"
printf '#!/bin/sh\nexit 1\n' > "$scratch/bin/gh"; chmod +x "$scratch/bin/gh"
png='iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg=='
for side in before after; do base64 -d <<<"$png" > "$scratch/out/$side/pair.png"; done
echo "pair: the pixel" > "$scratch/out/captions.txt"
export PATH="$scratch/bin:$PATH" GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

# "owner" rejects every push (a contributor without access); "fork" accepts.
git init -q --bare "$scratch/hub/owner/CraterBowl.git"
git init -q --bare "$scratch/hub/fork/CraterBowl.git"
printf '#!/bin/sh\necho "denied" >&2\nexit 1\n' > "$scratch/hub/owner/CraterBowl.git/hooks/pre-receive"
chmod +x "$scratch/hub/owner/CraterBowl.git/hooks/pre-receive"
git init -q "$work"
git -C "$work" config --add url."file://$scratch/hub/".insteadOf https://github.com/
git -C "$work" config --add url."file://$scratch/hub/".insteadOf git@github.com:
git -C "$work" remote add origin https://github.com/owner/CraterBowl.git
git -C "$work" remote add fork git@github.com:fork/CraterBowl.git

run() { "$work/scripts/pr_evidence.sh" 7 "$scratch/out" > "$scratch/log" 2>&1; }

# 1. Default remote (origin) rejects the push: non-zero exit, no table, no EVIDENCE OK.
status=0; run || status=$?
cat "$scratch/log"
[[ $status -ne 0 ]] || fail "rejected push exited 0"
! grep -q '^EVIDENCE OK' "$scratch/log" || fail "rejected push printed EVIDENCE OK"
! grep -q 'raw.githubusercontent' "$scratch/log" || fail "rejected push printed image links"
grep -q 'EVIDENCE_REMOTE' "$scratch/log" || fail "failure doesn't say how to push to a fork"

# 2. EVIDENCE_REMOTE=fork: pushed to the fork, links point at the fork's repo and commit.
EVIDENCE_REMOTE=fork run || { cat "$scratch/log"; fail "push to fork failed"; }
cat "$scratch/log"
sha="$(git -C "$scratch/hub/fork/CraterBowl.git" rev-parse refs/heads/pr-evidence/7)"
grep -q "^EVIDENCE OK  pr-evidence/7 @ ${sha:0:7}" "$scratch/log" || fail "EVIDENCE OK line doesn't match pushed sha"
grep -q "raw.githubusercontent.com/fork/CraterBowl/$sha/after-pair.png" "$scratch/log" \
  || fail "links don't point at fork/CraterBowl@$sha"
git -C "$scratch/hub/fork/CraterBowl.git" cat-file -e "$sha:before-pair.png" || fail "before PNG not pushed"
git -C "$scratch/hub/owner/CraterBowl.git" rev-parse -q --verify refs/heads/pr-evidence/7 >/dev/null \
  && fail "owner remote got a branch"

# 3. Re-running stacks on the fork's tip; REPO still overrides the link repo.
REPO=someone/Else EVIDENCE_REMOTE=fork run || { cat "$scratch/log"; fail "re-run failed"; }
sha2="$(git -C "$scratch/hub/fork/CraterBowl.git" rev-parse refs/heads/pr-evidence/7)"
[[ "$(git -C "$scratch/hub/fork/CraterBowl.git" rev-parse "$sha2^")" == "$sha" ]] || fail "re-run didn't stack on the old tip"
grep -q "raw.githubusercontent.com/someone/Else/$sha2/" "$scratch/log" || fail "REPO override ignored"

# 4. Unknown remote: fails before doing anything.
status=0; EVIDENCE_REMOTE=nope run || status=$?
[[ $status -ne 0 ]] && ! grep -q '^EVIDENCE OK' "$scratch/log" || { cat "$scratch/log"; fail "unknown remote didn't fail"; }

echo "PR EVIDENCE TEST PASS"
