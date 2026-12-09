#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
SRC="$ROOT/wrt_core/files/S20P-WIFI-YES/usr/bin/service-watchdog.sh"
test_dir=$(mktemp -d)
trap 'rm -rf -- "$test_dir"' EXIT
mkdir -p "$test_dir/init" "$test_dir/rcd" "$test_dir/bin" "$test_dir/state"

for svc in tailscale frps ttyd openclash scriptmgr cron; do
	cat >"$test_dir/init/$svc" <<'EOF'
#!/bin/sh
echo "$0 $*" >>"$TEST_INIT_LOG"
exit 0
EOF
	chmod +x "$test_dir/init/$svc"
done
cat >"$test_dir/bin/uci" <<'EOF'
#!/bin/sh
case "$*" in
	'get tailscale.settings.service_enabled'|'get ttyd.@ttyd[0].enable') echo 0 ;;
	'get openclash.config.enable') echo "${TEST_OPENCLASH_ENABLE:-0}" ;;
	*) exit 1 ;;
esac
EOF
cat >"$test_dir/bin/pidof" <<'EOF'
#!/bin/sh
exit 1
EOF
cat >"$test_dir/bin/etherwake" <<'EOF'
#!/bin/sh
exit 0
EOF
cat >"$test_dir/bin/ubus" <<'EOF'
#!/bin/sh
[ "$1" = list ] && echo luci.wol
exit 0
EOF
cat >"$test_dir/bin/scriptmgr" <<'EOF'
#!/bin/sh
exit 0
EOF
chmod +x "$test_dir/bin/"*

sed \
	-e "s|^export PATH=.*|export PATH=$test_dir/bin:/usr/sbin:/usr/bin:/sbin:/bin|" \
	-e "s|/etc/init.d/|$test_dir/init/|g" \
	-e "s|/etc/rc.d/|$test_dir/rcd/|g" \
	-e "s|/var/run/service-watchdog|$test_dir/state|g" \
	-e "s|/var/log/service-watchdog.log|$test_dir/watchdog.log|g" \
	-e "s|/etc/.no_openclash|$test_dir/.no_openclash|g" \
	-e "s|/tmp/netguard.state|$test_dir/netguard.state|g" \
	-e "s|/usr/bin/notify.sh|/bin/true|g" \
	-e "s|/usr/bin/scriptmgr|$test_dir/bin/scriptmgr|g" \
	"$SRC" >"$test_dir/watchdog.sh"

export TEST_INIT_LOG="$test_dir/init.log"
export TEST_OPENCLASH_ENABLE=0
PATH="$test_dir/bin:$PATH" sh "$test_dir/watchdog.sh" >/dev/null
[ ! -s "$TEST_INIT_LOG" ]
echo 'PASS: watchdog does not restart disabled services'

ln -s "$test_dir/init/openclash" "$test_dir/rcd/S99openclash"
printf 'STOPPED=1\n' >"$test_dir/netguard.state"
export TEST_OPENCLASH_ENABLE=1
PATH="$test_dir/bin:$PATH" sh "$test_dir/watchdog.sh" >/dev/null
[ ! -s "$TEST_INIT_LOG" ]
echo 'PASS: watchdog respects netguard fail-open state'
