#!/bin/sh
# Builds the single Windows exe. Needs Godot 4.6.3 as "godot" on PATH and its export templates.
set -e
cd "$(dirname "$0")/.."
mkdir -p build
godot --headless --import >/dev/null 2>&1 || true
godot --headless --export-release Windows build/BigNightOut.exe
ls -la build
