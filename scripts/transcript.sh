#!/bin/sh
# FILE=tests/fixtures/habits/nil.zig scripts/transcript.sh  (isolated folders, like the tests)
cd "$(dirname "$0")/.."
base="${ZDYM_TEST_HOME:-$(pwd)/.test-home}"
mkdir -p "$base/tmp"
export TMPDIR="$base/tmp" XDG_DATA_HOME="$base/data" XDG_STATE_HOME="$base/state" \
  XDG_CACHE_HOME="$base/cache" XDG_CONFIG_HOME="$base/config" NVIM_APPNAME=zdym-test
exec nvim --headless -u tests/minimal_init.lua -c "luafile scripts/transcript.lua"
