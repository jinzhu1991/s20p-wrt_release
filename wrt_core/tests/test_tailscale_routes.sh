#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
GUARD="$ROOT/wrt_core/files/S20P-WIFI-YES/usr/sbin/tailscale-route-guard"
FIX="$ROOT/wrt_core/files/S20P-WIFI-YES/usr/bin/ts-route-fix"
test_dir=$(mktemp -d)
trap 'rm -rf -- "$test_dir"' EXIT
mkdir -p "$test_dir/bin" "$test_dir/state" "$test_dir/logs"

cat >"$test_dir/bin/ip" <<'EOF'
#!/bin/sh
state=$TEST_IP_STATE
case "$*" in
	'-4 addr show dev tailscale0')
		[ -f "$state/tailscale0-up" ] && echo '    inet 100.64.0.1/32 scope global tailscale0'
		exit $?
		;;
	'link show tailscale0')
		[ -f "$state/tailscale0-up" ]
		exit $?
		;;
	'-4 rule show'|'rule show')
		cat "$state/rules"
		exit $?
		;;
	'-4 route show table 52')
		cat "$state/routes"
		exit $?
		;;
	'-4 rule add to '*)
		dest= table= pref=
		while [ $# -gt 0 ]; do
			case "$1" in
				to) dest=$2; shift 2 ;;
				lookup) table=$2; shift 2 ;;
				pref) pref=$2; shift 2 ;;
				*) shift ;;
			esac
		done
		[ "$dest" != "${TEST_FAIL_RULE:-}" ] || exit 1
		printf '%s: from all to %s lookup %s\n' "$pref" "$dest" "$table" >>"$state/rules"
		exit 0
		;;
	'-4 rule del to '*)
		dest= table= pref=
		while [ $# -gt 0 ]; do
			case "$1" in
				to) dest=$2; shift 2 ;;
				lookup) table=$2; shift 2 ;;
				pref) pref=$2; shift 2 ;;
				*) shift ;;
			esac
		done
		awk -v p="$pref" -v d="$dest" -v t="$table" '
			{
				prio = $1; sub(/:$/, "", prio)
				has_dest = 0; has_table = 0
				for (i = 2; i <= NF; i++) {
					if ($i == "to" && $(i + 1) == d) has_dest = 1
					if ($i == "lookup" && $(i + 1) == t) has_table = 1
				}
				if (!(prio == p && has_dest && has_table)) print
			}
		' "$state/rules" >"$state/rules.tmp"
		mv "$state/rules.tmp" "$state/rules"
		exit 0
		;;
	'-4 route replace '*)
		dest=$4
		[ "$dest" != "${TEST_FAIL_ROUTE:-}" ] || exit 1
		awk -v d="$dest" '$1 != d' "$state/routes" >"$state/routes.tmp"
		printf '%s dev tailscale0 scope link\n' "$dest" >>"$state/routes.tmp"
		mv "$state/routes.tmp" "$state/routes"
		exit 0
		;;
	*) exit 1 ;;
esac
EOF
cat >"$test_dir/bin/tailscale" <<'EOF'
#!/bin/sh
case "$1 $2" in
	'debug prefs') cat "$TEST_PREFS_FILE" ;;
	'status --json') cat "$TEST_STATUS_FILE" ;;
	*) exit 1 ;;
esac
EOF
cat >"$test_dir/bin/jsonfilter" <<'EOF'
#!/usr/bin/env python3
import json
import sys

expr = sys.argv[sys.argv.index("-e") + 1]
data = json.load(sys.stdin)
if expr == "@.RouteAll":
    value = data.get("RouteAll")
    if value is None:
        sys.exit(1)
    print("true" if value else "false")
elif expr == "@.Peer.*.PrimaryRoutes[*]":
    for peer in data.get("Peer", {}).values():
        for route in peer.get("PrimaryRoutes", []):
            print(route)
else:
    sys.exit(1)
EOF
cat >"$test_dir/bin/uci" <<'EOF'
#!/bin/sh
[ "$1 $2 $3" = '-q get tailscale.settings.accept_routes' ] || exit 1
printf '%s\n' "${TEST_ACCEPT_ROUTES:-0}"
EOF
cat >"$test_dir/bin/logger" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"$TEST_LOGGER_LOG"
EOF
cat >"$test_dir/bin/logdir" <<'EOF'
#!/bin/sh
printf '%s\n' "$TEST_LOG_DIR"
EOF
cat >"$test_dir/bin/sleep" <<'EOF'
#!/bin/sh
exit 0
EOF
cat >"$test_dir/init-tailscale" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"$TEST_RESTART_LOG"
EOF
chmod +x "$test_dir/bin/"* "$test_dir/init-tailscale"

sed \
	-e "s|/etc/init.d/tailscale|$test_dir/init-tailscale|g" \
	-e "s|/tmp/tailscale-route-restart|$test_dir/restart-state|g" \
	"$GUARD" >"$test_dir/guard.sh"
sed \
	-e "s|/usr/bin/logdir|$test_dir/bin/logdir|g" \
	-e "s|/usr/sbin/tailscale-route-guard|$test_dir/guard.sh|g" \
	-e "s|/etc/init.d/tailscale|$test_dir/init-tailscale|g" \
	-e "s|/tmp/tailscale-route-restart|$test_dir/restart-state|g" \
	"$FIX" >"$test_dir/fix.sh"
chmod +x "$test_dir/guard.sh" "$test_dir/fix.sh"

reset_state() {
	rm -f "$test_dir/state/"* "$test_dir/restart-state" "$test_dir/logger.log" "$test_dir/restart.log"
	: >"$test_dir/state/rules"
	: >"$test_dir/state/routes"
	: >"$test_dir/logs/ts-route-fix.log"
	: >"$test_dir/state/tailscale0-up"
	printf '{"RouteAll":false}\n' >"$test_dir/prefs.json"
	printf '{"Peer":{}}\n' >"$test_dir/status.json"
}
run_guard() {
	PATH="$test_dir/bin:$PATH" TEST_IP_STATE="$test_dir/state" \
		TEST_PREFS_FILE="$test_dir/prefs.json" TEST_STATUS_FILE="$test_dir/status.json" \
		TEST_ACCEPT_ROUTES="${TEST_ACCEPT_ROUTES:-0}" TEST_LOGGER_LOG="$test_dir/logger.log" \
		TEST_RESTART_LOG="$test_dir/restart.log" TEST_LOG_DIR="$test_dir/logs" \
		TEST_FAIL_ROUTE="${TEST_FAIL_ROUTE:-}" TEST_FAIL_RULE="${TEST_FAIL_RULE:-}" \
		sh "$test_dir/guard.sh" --once
}
run_fix() {
	PATH="$test_dir/bin:$PATH" TEST_IP_STATE="$test_dir/state" \
		TEST_PREFS_FILE="$test_dir/prefs.json" TEST_STATUS_FILE="$test_dir/status.json" \
		TEST_ACCEPT_ROUTES="${TEST_ACCEPT_ROUTES:-0}" TEST_LOGGER_LOG="$test_dir/logger.log" \
		TEST_RESTART_LOG="$test_dir/restart.log" TEST_LOG_DIR="$test_dir/logs" \
		TEST_FAIL_ROUTE="${TEST_FAIL_ROUTE:-}" TEST_FAIL_RULE="${TEST_FAIL_RULE:-}" \
		sh "$test_dir/fix.sh"
}
has_rule() { grep -Eq "^[0-9]+: from all to $1 lookup 52( |$)" "$test_dir/state/rules"; }
has_route() { grep -Eq "^$1 dev tailscale0( |$)" "$test_dir/state/routes"; }

reset_state
printf '900: from all to 100.64.0.0/10 lookup 520\n' >"$test_dir/state/rules"
printf '100.64.0.0/10 dev eth0 scope link\n' >"$test_dir/state/routes"
run_guard
has_rule '100\.64\.0\.0/10'
has_route '100\.64\.0\.0/10'
echo 'PASS: route guard rejects lookup 520 and wrong-device false positives'

reset_state
printf '900: from all to 100.64.0.0/10 lookup 520\n' >"$test_dir/state/rules"
printf '100.64.0.0/10 dev eth0 scope link\n' >"$test_dir/state/routes"
run_fix
has_rule '100\.64\.0\.0/10'
has_route '100\.64\.0\.0/10'
echo 'PASS: ts-route-fix rejects lookup 520 and wrong-device false positives'

reset_state
printf '5270: from all to 100.64.0.0/10 lookup 52\n' >"$test_dir/state/rules"
printf '100.64.0.0/10 dev tailscale0 scope link\n' >"$test_dir/state/routes"
run_guard
grep -Eq '^900: from all to 100\.64\.0\.0/10 lookup 52( |$)' "$test_dir/state/rules"
echo 'PASS: route guard upgrades a low-priority Tailscale rule'

reset_state
printf '5270: from all lookup 52\n900: from all to 100.64.0.0/10 lookup 52\n906: from all to 10.0.1.0/24 lookup 52\n100: from all to 10.0.2.0/24 lookup 52\n' >"$test_dir/state/rules"
printf '100.64.0.0/10 dev tailscale0 scope link\n' >"$test_dir/state/routes"
printf '{"RouteAll":true}\n' >"$test_dir/prefs.json"
printf '{"Peer":{"testpeer":{"PrimaryRoutes":["192.168.1.0/24"]}}}\n' >"$test_dir/status.json"
run_guard
has_route '192\.168\.1\.0/24'
has_rule '192\.168\.1\.0/24'
if has_rule '10\.0\.1\.0/24'; then
	echo 'FAIL: stale subnet rule remains' >&2
	exit 1
fi
has_rule '10\.0\.2\.0/24'
echo 'PASS: route guard restores advertised subnet routes and removes only owned stale rules'

reset_state
printf '5270: from all lookup 52\n900: from all to 100.64.0.0/10 lookup 52\n906: from all to 10.0.1.0/24 lookup 52\n' >"$test_dir/state/rules"
printf '100.64.0.0/10 dev tailscale0 scope link\n' >"$test_dir/state/routes"
printf '{"RouteAll":true}\n' >"$test_dir/prefs.json"
printf '{"Peer":{"testpeer":{"PrimaryRoutes":["192.168.1.0/24"]}}}\n' >"$test_dir/status.json"
run_fix
has_route '192\.168\.1\.0/24'
has_rule '192\.168\.1\.0/24'
if has_rule '10\.0\.1\.0/24'; then
	echo 'FAIL: ts-route-fix left a stale subnet rule' >&2
	exit 1
fi
echo 'PASS: ts-route-fix uses exact validation and the same route recovery'

reset_state
printf '5270: from all lookup 52\n900: from all to 100.64.0.0/10 lookup 52\n906: from all to 192.168.1.0/24 lookup 52\n' >"$test_dir/state/rules"
printf '100.64.0.0/10 dev tailscale0 scope link\n' >"$test_dir/state/routes"
printf '{"RouteAll":false}\n' >"$test_dir/prefs.json"
printf '{"Peer":{"testpeer":{"PrimaryRoutes":["192.168.1.0/24"]}}}\n' >"$test_dir/status.json"
run_guard
if has_route '192\.168\.1\.0/24' || has_rule '192\.168\.1\.0/24'; then
	echo 'FAIL: accept-routes=false was not respected' >&2
	exit 1
fi
echo 'PASS: disabled accept-routes does not fabricate peer subnet policy'

reset_state
printf '5270: from all lookup 52\n900: from all to 100.64.0.0/10 lookup 52\n' >"$test_dir/state/rules"
printf '100.64.0.0/10 dev tailscale0 scope link\n' >"$test_dir/state/routes"
printf '{"RouteAll":true}\n' >"$test_dir/prefs.json"
printf '{"Peer":{"testpeer":{"PrimaryRoutes":["192.168.1.0/24"]}}}\n' >"$test_dir/status.json"
TEST_FAIL_ROUTE='192.168.1.0/24' run_guard
[ "$(wc -l <"$test_dir/restart.log")" -eq 1 ]
TEST_FAIL_ROUTE='192.168.1.0/24' run_guard
[ "$(wc -l <"$test_dir/restart.log")" -eq 1 ]
echo 'PASS: failed subnet repair triggers a rate-limited safe Tailscale restart'
