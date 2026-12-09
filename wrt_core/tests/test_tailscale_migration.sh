#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
SRC="$ROOT/wrt_core/files/S20P-WIFI-YES/etc/uci-defaults/97-tailscale-luci-defaults"
test_dir=$(mktemp -d)
trap 'rm -rf -- "$test_dir"' EXIT
mkdir -p "$test_dir/bin" "$test_dir/state"

cat >"$test_dir/bin/uci" <<'EOF'
#!/bin/sh
while [ "${1:-}" = "-q" ]; do shift; done
cmd=${1:-}; shift || :
case "$cmd" in
	get)
		key=${1#tailscale.}
		key=$(printf '%s' "$key" | tr . /)
		if [ "$key" = settings ]; then
			[ -d "$TEST_UCI_STATE/settings" ]
			exit $?
		fi
		[ -f "$TEST_UCI_STATE/$key" ] || exit 1
		cat "$TEST_UCI_STATE/$key"
		;;
	set)
		arg=$1
		key=${arg%%=*}
		value=${arg#*=}
		key=${key#tailscale.}
		key=$(printf '%s' "$key" | tr . /)
		mkdir -p "$TEST_UCI_STATE/$(dirname "$key")"
		printf '%s\n' "$value" >"$TEST_UCI_STATE/$key"
		;;
	add_list)
		arg=$1
		key=${arg%%=*}
		value=${arg#*=}
		key=${key#tailscale.}
		key=$(printf '%s' "$key" | tr . /)
		mkdir -p "$TEST_UCI_STATE/$(dirname "$key")"
		printf '%s\n' "$value" >>"$TEST_UCI_STATE/$key"
		;;
	commit) : ;;
	*) exit 1 ;;
esac
EOF
cat >"$test_dir/bin/tailscale" <<'EOF'
#!/bin/sh
[ "${TEST_PREFS_FAIL:-0}" = 0 ] || exit 1
[ "$1 $2" = "debug prefs" ] || exit 1
printf '%s\n' "$TEST_PREFS"
EOF
cat >"$test_dir/bin/jsonfilter" <<'EOF'
#!/usr/bin/env python3
import json
import re
import sys

expr = sys.argv[sys.argv.index("-e") + 1]
if "-i" in sys.argv:
    with open(sys.argv[sys.argv.index("-i") + 1], encoding="utf-8") as handle:
        data = json.load(handle)
else:
    data = json.load(sys.stdin)
if expr == "@._profiles":
    print(data["_profiles"])
    sys.exit(0)
profile_match = re.fullmatch(r'@\["profile-(.*)"\]', expr)
if profile_match:
    print(data["profile-" + profile_match.group(1)])
    sys.exit(0)
if expr.startswith("@."):
    expr = expr[2:]
if expr == "WantRunning":
    value = data.get("WantRunning")
elif expr == "RouteAll":
    value = data.get("RouteAll")
elif expr == "AdvertiseDefaultRoute":
    value = data.get("AdvertiseDefaultRoute")
elif expr == "AdvertiseRoutes[*]":
    for item in data.get("AdvertiseRoutes", []):
        print(item)
    sys.exit(0)
elif expr == "ExitNodeIP":
    value = data.get("ExitNodeIP")
elif expr == "ExitNodeAllowLANAccess":
    value = data.get("ExitNodeAllowLANAccess")
elif expr == "RunSSH":
    value = data.get("RunSSH")
elif expr == "ShieldsUp":
    value = data.get("ShieldsUp")
elif expr == "RunWebClient":
    value = data.get("RunWebClient")
elif expr == "NoSNAT":
    value = data.get("NoSNAT")
elif expr == "CorpDNS":
    value = data.get("CorpDNS")
else:
    sys.exit(1)
if value is None:
    sys.exit(1)
if isinstance(value, bool):
    print("true" if value else "false")
else:
    print(value)
EOF
chmod +x "$test_dir/bin/"*

sed \
	-e "s|/etc/config/tailscale|$test_dir/tailscale.conf|g" \
	-e "s|/etc/rc.d/S80tailscale|$test_dir/S80tailscale|g" \
	-e "s|/var/run/tailscale-settings/dns_mode|$test_dir/dns_mode|g" \
	-e "s|/etc/tailscale/tailscaled.state|$test_dir/tailscaled.state|g" \
	"$SRC" >"$test_dir/migrate.sh"

reset_state() {
	rm -rf "$test_dir/state"
	mkdir -p "$test_dir/state/settings"
	: >"$test_dir/tailscale.conf"
	rm -f "$test_dir/S80tailscale" "$test_dir/dns_mode" "$test_dir/tailscaled.state"
}
run_migrate() {
	local prefs=${1:-}
	[ -n "$prefs" ] || prefs='{}'
	PATH="$test_dir/bin:$PATH" TEST_UCI_STATE="$test_dir/state" \
		TEST_PREFS="$prefs" TEST_PREFS_FAIL="${2:-0}" \
		sh "$test_dir/migrate.sh"
}
get() { cat "$test_dir/state/settings/$1"; }

reset_state
run_migrate '{"WantRunning":true,"RouteAll":false,"CorpDNS":false,"ShieldsUp":false,"AdvertiseRoutes":[],"RunSSH":false}'
[ "$(get service_enabled)" = 1 ]
[ "$(get accept_routes)" = 0 ]
[ "$(get dns_mode)" = disabled ]
[ "$(get shields_up)" = 0 ]
[ ! -e "$test_dir/state/settings/advertise_routes" ]
echo 'PASS: missing runtime settings are recovered from tailscale prefs'

reset_state
printf '1\n' >"$test_dir/state/settings/service_enabled"
printf '1\n' >"$test_dir/state/settings/accept_routes"
printf 'magicdns\n' >"$test_dir/state/settings/dns_mode"
printf '1\n' >"$test_dir/state/settings/shields_up"
printf '192.168.100.0/24\n' >>"$test_dir/state/settings/advertise_routes"
run_migrate '{"WantRunning":false,"RouteAll":false,"CorpDNS":false,"ShieldsUp":false,"AdvertiseRoutes":["10.0.1.0/24"],"RunSSH":false}'
[ "$(get service_enabled)" = 1 ]
[ "$(get accept_routes)" = 1 ]
[ "$(get dns_mode)" = magicdns ]
[ "$(get shields_up)" = 1 ]
[ "$(get advertise_routes)" = '192.168.100.0/24' ]
echo 'PASS: existing security, DNS and advertised-route settings are preserved'

reset_state
run_migrate '{"WantRunning":true,"RouteAll":true,"AdvertiseDefaultRoute":true,"AdvertiseRoutes":["192.168.100.0/24","10.0.1.0/24"],"ExitNodeIP":"100.64.0.2","ExitNodeAllowLANAccess":true,"RunSSH":true,"ShieldsUp":true,"RunWebClient":true,"NoSNAT":true,"CorpDNS":true}'
[ "$(get accept_routes)" = 1 ]
[ "$(get advertise_exit_node)" = 1 ]
[ "$(get advertise_routes)" = $'192.168.100.0/24\n10.0.1.0/24' ]
[ "$(get exit_node)" = '100.64.0.2' ]
[ "$(get exit_node_allow_lan_access)" = 1 ]
[ "$(get ssh)" = 1 ]
[ "$(get shields_up)" = 1 ]
[ "$(get runwebclient)" = 1 ]
[ "$(get nosnat)" = 1 ]
[ "$(get dns_mode)" = magicdns ]
echo 'PASS: advertised routes are rebuilt as a safe UCI list'

reset_state
printf '0\n' >"$test_dir/state/settings/shields_up"
run_migrate '{"ShieldsUp":true}'
[ "$(get shields_up)" = 1 ]
reset_state
printf '1\n' >"$test_dir/state/settings/shields_up"
run_migrate '{"ShieldsUp":false}'
[ "$(get shields_up)" = 1 ]
reset_state
run_migrate '{}' 1
[ "$(get shields_up)" = 1 ]
[ ! -e "$test_dir/state/settings/accept_routes" ]
[ ! -e "$test_dir/state/settings/dns_mode" ]
echo 'PASS: Shields Up is fail-closed and unknown runtime options are not invented'

reset_state
printf '0\n' >"$test_dir/state/settings/disable_magic_dns"
run_migrate '{"CorpDNS":false}'
[ "$(get dns_mode)" = magicdns ]
reset_state
printf '1\n' >"$test_dir/state/settings/disable_magic_dns"
run_migrate '{"CorpDNS":true}'
[ "$(get dns_mode)" = disabled ]
echo 'PASS: legacy MagicDNS setting is migrated without contacting the daemon'

reset_state
printf 'openwrt_forward\n' >"$test_dir/dns_mode"
run_migrate '{"CorpDNS":true}'
[ "$(get dns_mode)" = openwrt_forward ]
echo 'PASS: effective OpenWrt DNS forwarding mode is preserved'

reset_state
persisted_prefs='{"WantRunning":true,"RouteAll":true,"CorpDNS":true,"ShieldsUp":true,"AdvertiseRoutes":["192.168.100.0/24"],"RunSSH":true}'
profiles_b64=$(printf '%s' '{"profile-key":""}' | base64 -w0)
profile_b64=$(printf '%s' "$persisted_prefs" | base64 -w0)
python3 - "$test_dir/tailscaled.state" "$profiles_b64" "$profile_b64" <<'PY'
import json
import sys
with open(sys.argv[1], "w", encoding="utf-8") as handle:
    json.dump({"_profiles": sys.argv[2], "profile-profile-key": sys.argv[3]}, handle)
PY
run_migrate '{}' 1
[ "$(get service_enabled)" = 1 ]
[ "$(get accept_routes)" = 1 ]
[ "$(get dns_mode)" = magicdns ]
[ "$(get shields_up)" = 1 ]
[ "$(get advertise_routes)" = '192.168.100.0/24' ]
[ "$(get ssh)" = 1 ]
echo 'PASS: persisted Tailscale state is recovered when the daemon is not running'
