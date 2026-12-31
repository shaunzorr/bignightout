#!/bin/sh
# Usage: tests/run.sh solo | world | net | all   [--stub-city]
# Long parts run at the same time. --stub-city uses tests/stub_city.gd (collision only) in place of the real city.
cd "$(dirname "$0")/.."
F='^$|S_API|dlopen|steamclient|with error|leaked at exit|cleanup \(core|still in use|clear \(core'
S="$2"
run() { timeout "${T:-400}" godot --headless --fixed-fps 60 --path . -- --auto="$1" $S 2>&1 | grep -vE "$F" | sed "s/^/[$1] /"; }
real() { timeout "${T:-200}" godot --headless --path . -- --auto="$1" $S 2>&1 | grep -vE "$F" | sed "s/^/[$1] /"; }
case "$1" in
	net) real host & real join & wait ;;
	world) run world=streets & run world=drive & wait ;;
	all) run solo & run world=streets & run world=drive & wait; real host & real join & wait ;;
	*) run solo ;;
esac
