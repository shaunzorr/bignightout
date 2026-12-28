#!/usr/bin/env bash
# Two Godot processes, each with the real SteamLite library on a mock Steam: lobby, join, RPCs, 200 KB, disconnect.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP"/{project/scripts/net,project/native/bin,project/tests,sockets,home}
cp "$ROOT"/scripts/net/steam_*.gd "$TMP/project/scripts/net/"
cp "$ROOT"/tests/test_steam_native.gd "$TMP/project/tests/"
cp "$ROOT"/native/bin/steamlite.so.bin "$TMP/project/native/bin/"
g++ -std=c++17 -shared -fPIC -fvisibility=hidden -O1 "$ROOT/tests/test_steam_mock.cpp" -o "$TMP/project/native/bin/libsteam_api.so.bin"
printf 'config_version=5\n[application]\nconfig/name="SteamNativeTest"\n' > "$TMP/project/project.godot"
export MOCK_STEAM_DIR="$TMP/sockets" HOME="$TMP/home" XDG_DATA_HOME="$TMP/home/data"
GODOT="${GODOT:-godot}"
"$GODOT" --headless --path "$TMP/project" --import > /dev/null 2>&1 || true
run() { timeout 60 "$GODOT" --headless --path "$TMP/project" -s tests/test_steam_native.gd; }
MOCK_STEAM_ID=76561190000000001 run > "$TMP/host.log" 2>&1 & HOST=$!
sleep 1
FAIL=0
MOCK_STEAM_ID=76561190000000002 run > "$TMP/guest.log" 2>&1 || FAIL=1
wait $HOST || FAIL=1
sed 's/^/host:  /' "$TMP/host.log"; sed 's/^/guest: /' "$TMP/guest.log"
[ $FAIL = 0 ] && echo "PASSED" || { echo "FAILED"; exit 1; }
