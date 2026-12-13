#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
LUA=${LUA:-$(command -v lua5.1 || command -v lua || true)}
if [ -z "$LUA" ]; then
	echo 'SKIP: Lua 5.1 interpreter not available'
	exit 0
fi

test_dir=$(mktemp -d)
trap 'rm -rf -- "$test_dir"' EXIT
"$LUA" "$ROOT/wrt_core/tests/test_reachability_controller.lua" \
	"$ROOT/wrt_core/files/S20P-WIFI-YES/usr/lib/lua/luci/controller/reachability_card.lua" \
	"$test_dir"
