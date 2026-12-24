#!/usr/bin/env bash
# Stands in for wine under WSL (#46): export.sh points Godot's export/windows/wine setting here, so
# rcedit.exe runs natively through WSL interop. Windows programs can't open Linux paths, so every
# argument that names an existing file is translated with wslpath.
# Usage (by Godot): wsl_exe.sh <program.exe> [args...]
exe=$1; shift
args=()
for a in "$@"; do
  [ -e "$a" ] && a=$(wslpath -w "$a")
  args+=("$a")
done
exec "$exe" "${args[@]}"
