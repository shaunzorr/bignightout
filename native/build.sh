#!/usr/bin/env bash
# Builds native/bin/steamlite.{dll,so}.bin. Needs: git, scons, g++, x86_64-w64-mingw32-g++-posix, objdump.
# usage: native/build.sh [work dir]
# To use existing checkouts set GODOT_CPP (godot-cpp) and STEAM_REDIST (a Facepunch.Steamworks checkout).
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
WORK="${1:-${TMPDIR:-/tmp}/steamlite-build}"
GODOT_CPP_REV=7d69bf214ce5f4bd2a75ce9047f606bdd536e679
STEAM_REDIST_REV=306461178dd74552b104f1b9d51233741c6e2d4b
JOBS="${JOBS:-4}"
mkdir -p "$WORK" "$HERE/bin"

fetch() { # url rev dir
	[ -d "$3/.git" ] || git init -q "$3"
	git -C "$3" fetch -q --depth 1 "$1" "$2"
	git -C "$3" checkout -q FETCH_HEAD
}
if [ -z "${GODOT_CPP:-}" ]; then
	GODOT_CPP="$WORK/godot-cpp"
	fetch https://github.com/godotengine/godot-cpp "$GODOT_CPP_REV" "$GODOT_CPP"
fi
if [ -z "${STEAM_REDIST:-}" ]; then
	STEAM_REDIST="$WORK/steam-redist"
	fetch https://github.com/Facepunch/Facepunch.Steamworks "$STEAM_REDIST_REV" "$STEAM_REDIST"
fi

# godot-cpp calls plain x86_64-w64-mingw32-*: point it at the posix-threads variant.
MINGW="$WORK/mingw"
mkdir -p "$MINGW/bin"
for t in g++:g++-posix gcc:gcc-posix gcc-ar:gcc-ar-posix gcc-ranlib:gcc-ranlib-posix ar:ar ranlib:ranlib; do
	printf '#!/bin/sh\nexec x86_64-w64-mingw32-%s "$@"\n' "${t#*:}" > "$MINGW/bin/x86_64-w64-mingw32-${t%%:*}"
	chmod +x "$MINGW/bin/x86_64-w64-mingw32-${t%%:*}"
done

build_lib() { # platform extra...
	local p="$1"; shift
	(cd "$GODOT_CPP" && scons -s -j"$JOBS" platform="$p" arch=x86_64 target=template_release api_version=4.6 \
		build_profile="$HERE/src/build_profile.json" optimize=size lto=none debug_symbols=no "$@")
}
INC=(-I"$GODOT_CPP/include" -I"$GODOT_CPP/gen/include")
FLAGS=(-std=c++17 -Os -fno-exceptions -ffunction-sections -fdata-sections -fvisibility=hidden -Wall -DNDEBUG)
LIB="$GODOT_CPP/bin/libgodot-cpp"

build_lib windows use_mingw=yes mingw_prefix="$MINGW"
x86_64-w64-mingw32-g++-posix "${FLAGS[@]}" -DWINDOWS_ENABLED "${INC[@]}" "$HERE/src/steamlite.cpp" "$LIB.windows.template_release.x86_64.a" \
	-shared -static -static-libgcc -static-libstdc++ -Wl,--gc-sections -s -o "$HERE/bin/steamlite.dll.bin"

build_lib linux
g++ "${FLAGS[@]}" -fPIC -DLINUX_ENABLED -DUNIX_ENABLED "${INC[@]}" "$HERE/src/steamlite.cpp" "$LIB.linux.template_release.x86_64.a" \
	-shared -static-libgcc -static-libstdc++ -Wl,--gc-sections -Wl,--no-undefined -s -ldl -o "$HERE/bin/steamlite.so.bin"

cp "$STEAM_REDIST/UnityPlugin/redistributable_bin/win64/steam_api64.dll" "$HERE/bin/steam_api64.dll.bin"
cp "$STEAM_REDIST/UnityPlugin/redistributable_bin/linux64/libsteam_api.so" "$HERE/bin/libsteam_api.so.bin"
chmod 644 "$HERE"/bin/*.bin

# Every symbol that the code asks for must be exported by the shipped Steam libraries.
x86_64-w64-mingw32-objdump -p "$HERE/bin/steam_api64.dll.bin" | grep -oE 'SteamAPI_[A-Za-z0-9_]+' | sort -u > "$WORK/win.txt"
objdump -T "$HERE/bin/libsteam_api.so.bin" | grep -oE 'SteamAPI_[A-Za-z0-9_]+' | sort -u > "$WORK/linux.txt"
grep -oE '"SteamAPI_[A-Za-z0-9_]+"' "$HERE/src/steam_abi.h" | tr -d '"' | sort -u > "$WORK/want.txt"
for f in win linux; do
	missing="$(comm -23 "$WORK/want.txt" "$WORK/$f.txt")"
	[ -z "$missing" ] || { echo "missing in the $f Steam library: $missing" >&2; exit 1; }
done
echo "OK: $(wc -l < "$WORK/want.txt") Steam symbols found in both libraries"
x86_64-w64-mingw32-objdump -p "$HERE/bin/steamlite.dll.bin" | grep 'DLL Name'
ls -l "$HERE/bin"
