#!/bin/sh
# Usage: tests/run.sh solo | net
cd "$(dirname "$0")/.."
F='^$|S_API|dlopen|steamclient|with error|leaked at exit|cleanup \(core|still in use|clear \(core'
run() { timeout "${T:-110}" godot --headless --fixed-fps 60 --path . -- --auto="$1" 2>&1 | grep -vE "$F"; }
real() { timeout "${T:-110}" godot --headless --path . -- --auto="$1" 2>&1 | grep -vE "$F" | sed "s/^/[$1] /"; }
case "$1" in
	net) real host & real join & wait ;;
	*) run solo ;;
esac
