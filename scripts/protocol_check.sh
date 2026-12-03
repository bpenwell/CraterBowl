#!/usr/bin/env bash
# Protocol.VERSION bump check (#223). Fails when the wire or the sim changed since the merge base of
# BASE and HEAD but `const VERSION` in src/net/protocol.gd didn't go up. Rule: docs/design/netcode.md
# "When to bump Protocol.VERSION". CI runs it on every PR (.github/workflows/protocol-check.yml).
#   ./scripts/protocol_check.sh origin/main [HEAD]
# Opt-out for a provably host-only change (AI-only, tuning the client never sees):
# PROTOCOL_OPT_OUT=true. CI sets it from a `[no-protocol-bump]` line in the PR body or the
# `protocol-unchanged` label.
# ponytail: watches whole files, so host-only edits in them need the opt-out; list exclusions here if
# that gets noisy.
set -euo pipefail
base_ref="${1:?usage: protocol_check.sh BASE [HEAD]}"
head="${2:-HEAD}"
watched=(src/sim src/net/protocol.gd src/net/wire_check.gd src/net/net_session.gd 'src/net/mm_*.gd')

base="$(git merge-base "$base_ref" "$head")"
changed="$(git diff --name-only "$base" "$head" -- "${watched[@]}")"
if [[ -z "$changed" ]]; then
  echo "PROTOCOL CHECK PASS: no wire or sim files changed"
  exit 0
fi

version() { git show "$1:src/net/protocol.gd" 2>/dev/null | sed -n 's/^const VERSION := \([0-9][0-9]*\).*/\1/p'; }
old="$(version "$base")"
new="$(version "$head")"
[[ -n "$new" ]] || { echo "PROTOCOL CHECK FAIL: no 'const VERSION := N' in src/net/protocol.gd at $head" >&2; exit 1; }
if [[ -n "$old" ]] && (( new > old )); then
  echo "PROTOCOL CHECK PASS: Protocol.VERSION $old -> $new"
  exit 0
fi
if [[ "${PROTOCOL_OPT_OUT:-}" == true ]]; then
  echo "PROTOCOL CHECK PASS: opted out ([no-protocol-bump] / protocol-unchanged), Protocol.VERSION stays $new"
  exit 0
fi
{
  echo "PROTOCOL CHECK FAIL: wire or sim files changed but Protocol.VERSION stayed ${old:-?} -> $new:"
  sed 's/^/  /' <<<"$changed"
  echo "Bump it in src/net/protocol.gd (docs/design/netcode.md \"When to bump Protocol.VERSION\")."
  echo "Host-only change the client never sees? Add a [no-protocol-bump] line to the PR body"
  echo "or the protocol-unchanged label, and say why in the PR."
} >&2
exit 1
