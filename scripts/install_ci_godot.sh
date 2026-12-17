#!/usr/bin/env bash
# Install the pinned Linux engine on an Actions runner.
set -euo pipefail

runner_temp="${RUNNER_TEMP:?Set RUNNER_TEMP to the runner temporary directory}"
binary=Godot_v4.3-stable_linux.x86_64
url="${1:-https://github.com/godotengine/godot-builds/releases/download/4.3-stable/$binary.zip}"
archive="$runner_temp/godot.zip"

# A release asset can return a temporary 403, which curl's default retry policy skips.
# The outer deadline covers all attempts and any delay requested by the server.
status=0
timeout --kill-after=5s 150s curl --fail --location --silent --show-error \
  --retry 3 --retry-all-errors --retry-delay 1 --connect-timeout 15 --max-time 90 \
  --remove-on-error --output "$archive" "$url" || status=$?
if (( status != 0 )); then
  printf 'Godot 4.3 download failed (exit %s).\n' "$status" >&2
  exit "$status"
fi

unzip -qo "$archive" -d "$runner_temp"
mv "$runner_temp/$binary" "$runner_temp/godot"
