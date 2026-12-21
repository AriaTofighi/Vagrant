#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
if [ -z "${GODOT:-}" ] && [ -x /Applications/Godot.app/Contents/MacOS/Godot ]; then
    GODOT=/Applications/Godot.app/Contents/MacOS/Godot
fi
engine=${GODOT:-godot}
"$engine" --headless --path godot --import
exec "$engine" --path godot "$@" --script res://tools/wave_arena_demo.gd -- replay "$PWD/docs/arena/wave10"
