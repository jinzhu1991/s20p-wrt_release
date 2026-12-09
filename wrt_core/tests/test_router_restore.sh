#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
RESTORE="$ROOT/wrt_core/files/S20P-WIFI-YES/usr/sbin/router-restore"
BACKUP="$ROOT/wrt_core/files/S20P-WIFI-YES/usr/sbin/router-backup"
export MAINTENANCE_LIB="$ROOT/wrt_core/files/S20P-WIFI-YES/usr/lib/libmaintenance.sh"

test_dir=$(mktemp -d)
export MAINT_LOCK="$test_dir/maintenance.lock"
trap 'rm -rf -- "$test_dir"' EXIT
mkdir -p "$test_dir/bin" "$test_dir/mixed/etc/config" "$test_dir/mixed/opt"
printf 'config\n' >"$test_dir/mixed/etc/config/network"
printf 'private\n' >"$test_dir/mixed/opt/data.txt"
cat >"$test_dir/mixed/s20p-backup.manifest" <<'EOF'
S20P_BACKUP=1
MODE=mixed
DATA_PATHS=opt
EOF
tar -czf "$test_dir/mixed.tar.gz" -C "$test_dir/mixed" \
	etc/config/network opt/data.txt s20p-backup.manifest

cat >"$test_dir/bin/sysupgrade" <<'EOF'
#!/bin/sh
case "$1" in
	-b) : >"$2" ;;
	-r) [ "${TEST_FAIL_RESTORE:-0}" = "1" ] && exit 1; tar -tzf "$2" >"$TEST_RESTORED_LIST" ;;
	*) exit 1 ;;
esac
EOF
cat >"$test_dir/bin/reboot" <<'EOF'
#!/bin/sh
exit 0
EOF
cat >"$test_dir/bin/sleep" <<'EOF'
#!/bin/sh
exit 0
EOF
chmod +x "$test_dir/bin/"*

PATH="$test_dir/bin:$PATH" TEST_RESTORED_LIST="$test_dir/restored.list" \
	MAINTENANCE_LIB="$ROOT/wrt_core/files/S20P-WIFI-YES/usr/lib/libmaintenance.sh" \
	MAINT_LOCK="$test_dir/maintenance.lock" \
	RESTORE_STATUS="$test_dir/restore.status" \
	sh "$RESTORE" "$test_dir/mixed.tar.gz" >/dev/null
[ "$(cat "$test_dir/restore.status")" = "success" ]

grep -qx 'etc/config/network' "$test_dir/restored.list"
if grep -q '^opt' "$test_dir/restored.list"; then
	echo 'FAIL: config-only restore included data paths' >&2
	exit 1
fi
echo 'PASS: config-only restore filters data from mixed archives'

if PATH="$test_dir/bin:$PATH" TEST_RESTORED_LIST="$test_dir/restored.list" \
	TEST_FAIL_RESTORE=1 MAINT_LOCK="$test_dir/maintenance.lock" \
	RESTORE_STATUS="$test_dir/restore.status" \
	sh "$RESTORE" "$test_dir/mixed.tar.gz" >/dev/null 2>&1; then
	echo 'FAIL: failed restore reported success' >&2
	exit 1
fi
grep -qx 'failed:1' "$test_dir/restore.status"
echo 'PASS: failed restore publishes failure status'

mkdir -p "$test_dir/badpath/etc/config" "$test_dir/badpath/opt"
printf 'config\n' >"$test_dir/badpath/etc/config/network"
printf 'private\n' >"$test_dir/badpath/opt/data.txt"
cat >"$test_dir/badpath/s20p-backup.manifest" <<'EOF'
S20P_BACKUP=1
MODE=mixed
DATA_PATHS=/.
EOF
tar -czf "$test_dir/badpath.tar.gz" -C "$test_dir/badpath" \
	etc/config/network opt/data.txt s20p-backup.manifest
if sh "$RESTORE" --check "$test_dir/badpath.tar.gz" >/dev/null 2>&1; then
	echo 'FAIL: unsafe data path was accepted' >&2
	exit 1
fi
echo 'PASS: unsafe data paths are rejected'

mkdir -p "$test_dir/emptydata/etc/config" "$test_dir/emptydata/opt"
printf 'config\n' >"$test_dir/emptydata/etc/config/network"
printf 'private\n' >"$test_dir/emptydata/opt/data.txt"
cat >"$test_dir/emptydata/s20p-backup.manifest" <<'EOF'
S20P_BACKUP=1
MODE=mixed
DATA_PATHS=
EOF
tar -czf "$test_dir/emptydata.tar.gz" -C "$test_dir/emptydata" \
	etc/config/network opt/data.txt s20p-backup.manifest
if sh "$RESTORE" --check "$test_dir/emptydata.tar.gz" >/dev/null 2>&1; then
	echo 'FAIL: mixed backup without data paths was accepted' >&2
	exit 1
fi
echo 'PASS: mixed backup without data paths is rejected'

mkdir -p "$test_dir/dotpath/etc/config"
printf 'config\n' >"$test_dir/dotpath/etc/config/network"
tar -czf "$test_dir/dotpath.tar.gz" -C "$test_dir/dotpath" ./etc/config/network
if sh "$RESTORE" --check "$test_dir/dotpath.tar.gz" >/dev/null 2>&1; then
	echo 'FAIL: dot path archive member was accepted' >&2
	exit 1
fi
echo 'PASS: dot path archive members are rejected'

# Exercise the backup path normalizer without running the backup entry point.
eval "$(sed -n '/^normalize_path()/,/^}/p' "$BACKUP")"
[ "$(normalize_path /opt/share/iptv)" = 'opt/share/iptv' ]
for path in /. /opt//data /opt/../data '/opt/my data' /; do
	if normalize_path "$path" >/dev/null 2>&1; then
		echo "FAIL: unsafe backup path was accepted: $path" >&2
		exit 1
	fi
done
echo 'PASS: backup path normalizer rejects unsafe paths'
