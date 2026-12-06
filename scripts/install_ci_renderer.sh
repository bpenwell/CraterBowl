#!/usr/bin/env bash
# Install the software renderer from the Ubuntu 24.04 Actions image's own archives.
set -euo pipefail

ubuntu_sources="${1:-/etc/apt/sources.list.d/ubuntu.sources}"
if [[ ! -r "$ubuntu_sources" ]]; then
  echo "Ubuntu APT sources not found: $ubuntu_sources" >&2
  exit 2
fi

packages=(xvfb xauth libgl1-mesa-dri libgl1)

# The hosted image already ships all four, so skip apt and its mirrors when it does (#692).
missing=0
for pkg in "${packages[@]}"; do
  # shellcheck disable=SC2016  # ${db:Status-Status} is a dpkg-query field, not a shell expansion
  [[ "$(dpkg-query -W -f='${db:Status-Status}' "$pkg" 2>/dev/null)" == installed ]] || missing=1
done
if (( missing == 0 )); then
  echo "Renderer packages already installed; skipping apt."
  exit 0
fi

# Scope both operations to the Ubuntu archive definitions for this job. A stalled mirror
# once hung `update` until the 30-minute job timeout (#692): apt's own timeouts catch a dead
# connection, and the step deadline catches anything that still trickles along.
apt_opts=(-o "Dir::Etc::SourceList=$ubuntu_sources" -o Dir::Etc::SourceParts=-
  -o Acquire::http::Timeout=30 -o Acquire::https::Timeout=30 -o Acquire::Retries=3)
step_timeout="${APT_STEP_TIMEOUT:-150}"

# Run one apt-get step under the deadline and retry it once if it times out. Other
# failures stop at once: apt already retried the network itself.
apt_step() {
  local attempt status=0
  for attempt in 1 2; do
    status=0
    timeout -k 10 "$step_timeout" sudo apt-get "${apt_opts[@]}" "$@" || status=$?
    if (( status != 124 && status != 137 )); then
      return "$status"
    fi
    echo "apt-get $1 timed out after ${step_timeout}s (attempt $attempt of 2)" >&2
  done
  echo "Renderer install failed: the Ubuntu mirror stalled twice (#692). Re-run the job." >&2
  return "$status"
}

apt_step update --error-on=any
apt_step install -y "${packages[@]}"
