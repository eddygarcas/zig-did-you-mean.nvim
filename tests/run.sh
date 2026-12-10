#!/bin/sh
# Runs the tests headlessly, with Neovim's folders and temporary files kept apart from the user's.
# ZIG=/path/to/zig picks the zig (default: the one on PATH). SPEC=name and TEST=name pick tests.
set -e
cd "$(dirname "$0")/.."
base="${ZDYM_TEST_HOME:-$(pwd)/.test-home}"
mkdir -p "$base/tmp" "$base/data" "$base/state" "$base/cache" "$base/config"
export TMPDIR="$base/tmp" XDG_DATA_HOME="$base/data" XDG_STATE_HOME="$base/state" \
  XDG_CACHE_HOME="$base/cache" XDG_CONFIG_HOME="$base/config" NVIM_APPNAME=zdym-test
exec nvim --headless -u tests/minimal_init.lua -c "lua require('tests.run')"
