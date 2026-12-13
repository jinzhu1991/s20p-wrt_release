#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
source <(sed 's/\r$//' "$ROOT/wrt_core/modules/custom_feed.sh")

test_dir=$(mktemp -d)
trap 'rm -rf -- "$test_dir"' EXIT
mkdir -p "$test_dir/base" "$test_dir/repo"
git -C "$test_dir/repo" init -q
git -C "$test_dir/repo" config user.email test@example.com
git -C "$test_dir/repo" config user.name Test
printf 'one\n' >"$test_dir/repo/file"
git -C "$test_dir/repo" add file
git -C "$test_dir/repo" commit -qm one
sha=$(git -C "$test_dir/repo" rev-parse HEAD)
printf 'label|%s|repo|main\n' "$sha" >"$test_dir/base/custom_feed.lock"
BASE_PATH="$test_dir/base"
pin_repo_to_commit "$test_dir/repo" label >/dev/null
[ "$(git -C "$test_dir/repo" rev-parse HEAD)" = "$sha" ]
echo 'PASS: valid custom feed pin is checked out'

printf 'label|%040d|repo|main\n' 0 >"$test_dir/base/custom_feed.lock"
if pin_repo_to_commit "$test_dir/repo" label >/dev/null 2>&1; then
	echo 'FAIL: invalid custom feed pin was ignored' >&2
	exit 1
fi
echo 'PASS: invalid custom feed pin fails the build'
