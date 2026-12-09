#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
test_dir=$(mktemp -d)
trap 'rm -rf -- "$test_dir"' EXIT
export MAINT_LOCK="$test_dir/maintenance.lock"
export CRON_LOCK="$test_dir/cron.lock"
# shellcheck disable=SC1091
source "$ROOT/wrt_core/files/S20P-WIFI-YES/usr/lib/libmaintenance.sh"

maintenance_acquire
if maintenance_acquire; then
	echo 'FAIL: concurrent maintenance lock was allowed' >&2
	exit 1
fi
maintenance_release
maintenance_acquire
maintenance_release
echo 'PASS: maintenance lock serializes and releases'

cron_acquire
if mkdir "$CRON_LOCK" 2>/dev/null; then
	echo 'FAIL: cron lock was not held' >&2
	exit 1
fi
cron_release
cron_acquire
cron_release
echo 'PASS: cron lock serializes and releases'
