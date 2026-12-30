#!/usr/bin/env bash
# Build release zips for every platform into build/dist/:
#   CraterBowl-<version>-windows.zip / -linux.zip / -macos.zip
# Needs Godot 4.3 export templates (~/.local/share/godot/export_templates/4.3.stable).
# Usage: ./scripts/export.sh [Linux|Windows|macOS ...]   (default: all)
set -uo pipefail
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
VERSION="$(tr -d '[:space:]' < VERSION)"
PLATFORMS=("$@"); [ ${#PLATFORMS[@]} -eq 0 ] && PLATFORMS=(Linux Windows macOS)
TPL="$HOME/.local/share/godot/export_templates/4.3.stable"
[ -f "$TPL/linux_release.x86_64" ] || { echo "Missing export templates in $TPL (see docs/features/out-of-game.md, Distribution)"; exit 2; }
# Keep project.godot + export presets in sync with VERSION
sed -i "s/^config\/version=.*/config\/version=\"$VERSION\"/" project.godot
sed -i "s/^application\/\(file\|product\)_version=.*/application\/\1_version=\"$VERSION.0\"/; s/^application\/\(short_\)\?version=.*/application\/\1version=\"$VERSION\"/" export_presets.cfg
# Windows exe icon + version info (#46): with application/modify_resources on, Godot 4.3 runs rcedit.exe on
# the exe, through `wine` on Linux (editor settings export/windows/rcedit + wine). rcedit is pinned and
# checksummed (same bytes as npm rcedit@5.0.2 bin/); the settings live in a throwaway config dir so the
# user's own Godot editor settings are untouched. No wine: WSL runs the exe natively (scripts/wsl_exe.sh).
RCEDIT_URL=https://github.com/electron/rcedit/releases/download/v2.0.0/rcedit-x64.exe
RCEDIT_SHA256=3e7801db1a5edbec91b49a24a094aad776cb4515488ea5a4ca2289c400eade2a
rcedit_setup() {
  local rc="${XDG_CACHE_HOME:-$HOME/.cache}/crater-bowl/rcedit-x64-v2.0.0.exe" runner
  if command -v wine >/dev/null; then runner=$(command -v wine)
  elif grep -qi microsoft /proc/version 2>/dev/null; then runner="$PWD/scripts/wsl_exe.sh"
  else echo "WARN: wine not found, so the Windows exe keeps Godot's default icon (install wine, #46)"; return; fi
  if ! echo "$RCEDIT_SHA256  $rc" | sha256sum -c --status 2>/dev/null; then
    mkdir -p "$(dirname "$rc")"
    if ! { curl -fsSL -o "$rc.part" "$RCEDIT_URL" && echo "$RCEDIT_SHA256  $rc.part" | sha256sum -c --status; }; then
      rm -f "$rc.part"; echo "WARN: rcedit download or checksum failed, so the Windows exe keeps Godot's default icon"; return
    fi
    mv "$rc.part" "$rc" && chmod +x "$rc"
  fi
  XDG_CONFIG_HOME=$(mktemp -d); export XDG_CONFIG_HOME; trap 'rm -rf "$XDG_CONFIG_HOME"' EXIT
  mkdir -p "$XDG_CONFIG_HOME/godot"
  printf '[gd_resource type="EditorSettings" format=3]\n\n[resource]\nexport/windows/rcedit = "%s"\nexport/windows/wine = "%s"\n' \
    "$rc" "$runner" > "$XDG_CONFIG_HOME/godot/editor_settings-4.3.tres"
}
[[ " ${PLATFORMS[*]} " == *" Windows "* ]] && rcedit_setup
"$GODOT" --headless --path . --import >/dev/null 2>&1 || true
rm -rf build/dist && mkdir -p build/dist
fail=0
for p in "${PLATFORMS[@]}"; do
  lower=$(echo "$p" | tr '[:upper:]' '[:lower:]')
  out=$(awk -v n="name=\"$p\"" '$0==n{f=1} f&&/^export_path=/{gsub(/export_path=|"/,"");print;exit}' export_presets.cfg)
  rm -rf "$(dirname "$out")"; mkdir -p "$(dirname "$out")"
  if ! timeout 600 "$GODOT" --headless --path . --export-release "$p" "$out" > "build/export-$lower.log" 2>&1 || [ ! -s "$out" ]; then
    echo "EXPORT FAIL $p (build/export-$lower.log)"; fail=1; continue
  fi
  if [ "$p" = Windows ]; then
    # Godot logs "rcedit (<exe>): <its output>" and flags only some failures ("sh: wine: Permission denied"
    # passes), so success = rcedit printed nothing and no "Resources Modification" warning.
    log="build/export-$lower.log"
    if grep -qE '^rcedit \(.*\): ?$' "$log" && ! grep -q "Resources Modification" "$log"; then echo "WINDOWS ICON SET (rcedit)"
    else grep -hE '^rcedit \(|Resources Modification' "$log"; echo "WARN: the Windows exe keeps Godot's default icon ($log, #46)"; fi
  fi
  zip="build/dist/CraterBowl-$VERSION-$lower.zip"
  if [ "$p" = macOS ]; then cp "$out" "$zip"   # Godot already zips the .app
  else
    cp deploy/README-player.txt "$(dirname "$out")/README.txt"
    python3 - "$(dirname "$out")" "$zip" <<'PY'
import os, sys, zipfile
src, dst = sys.argv[1], sys.argv[2]
with zipfile.ZipFile(dst, "w", zipfile.ZIP_DEFLATED) as z:
    for root, _, files in os.walk(src):
        for f in files:
            p = os.path.join(root, f)
            info = zipfile.ZipInfo.from_file(p, os.path.relpath(p, src))
            info.compress_type = zipfile.ZIP_DEFLATED
            with open(p, "rb") as fh:
                z.writestr(info, fh.read())   # keeps the executable bit
PY
  fi
  echo "BUILT $zip ($(du -h "$zip" | cut -f1))"
done
# Boot check: the exported Linux build must start headless and run a practice drill cleanly: no
# engine `ERROR:` line (scripts/engine_errors.sh, which covers SCRIPT ERROR too). The release
# template logs errors the editor binary doesn't (#913), so smoke's clean boot doesn't vouch for it.
if [ -x build/linux/CraterBowl.x86_64 ]; then
  . scripts/engine_errors.sh
  boot=build/export-boot.log
  timeout 60 build/linux/CraterBowl.x86_64 --headless --quit-after 240 -- --practice=passing \
    --profile-file=user://test_export_profile.json > "$boot" 2>&1
  if engine_errors "$boot"; then echo "EXPORT BOOT CHECK FAIL: engine errors in the exported build ($boot)"; fail=1
  elif ! grep -q "Crater Bowl v$VERSION" "$boot"; then tail -20 "$boot"; echo "EXPORT BOOT CHECK FAIL: no version line ($boot)"; fail=1
  else echo "EXPORT BOOT CHECK PASS (v$VERSION)"; fi
fi
exit $fail
