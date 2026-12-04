#!/bin/sh
# S20P live recovery: correct the Tailscale start_service patch (BACKLOG B-005).
#
# Safe to run on a live router: if tailscaled is already running the init file
# is fixed without restarting the daemon. The bad first version of the patch
# returned early from start_service(), which made procd drop the instance.
set -e

TS=/etc/init.d/tailscale
[ -f "$TS" ] || { echo "missing $TS"; exit 1; }

BK=/root/tailscale-routefix-$(date +%Y%m%d-%H%M%S)
mkdir -p "$BK"
cp -a "$TS" "$BK/tailscale.init" 2>/dev/null || true

# 1. Drop a previous bad early-return block, if present.
sed -i '/# S20P: never run tailscaled --cleanup/,/^  fi$/d' "$TS"

# 2. Apply the correct patch: skip cleanup only while the daemon runs, but keep
#    the procd instance declaration so `start` on a live service is a no-op.
if ! grep -q 'S20P: skip cleanup while running' "$TS"; then
	awk '
	  /^[[:space:]]*\/usr\/sbin\/tailscaled --cleanup[[:space:]]*$/ && !done {
	    match($0, /^[[:space:]]*/)
	    ind = substr($0, 1, RLENGTH)
	    print ind "# S20P: skip cleanup while running (see BACKLOG B-005)"
	    print ind "if ! pidof tailscaled >/dev/null 2>&1; then"
	    print ind "  /usr/sbin/tailscaled --cleanup"
	    print ind "fi"
	    done = 1
	    next
	  }
	  { print }
	' "$TS" > "$TS.new" && mv "$TS.new" "$TS"
fi
chmod 755 "$TS"
sh -n "$TS"

if pidof tailscaled >/dev/null 2>&1; then
	echo "tailscaled alive; init fixed without restart"
else
	echo "tailscaled down; starting"
	/etc/init.d/tailscale start
fi

sleep 10
[ -x /usr/sbin/tailscale-route-guard ] && /usr/sbin/tailscale-route-guard --once 2>/dev/null || true
echo "backup=$BK"
echo "pid=$(pidof tailscaled)"
echo "route=$(ip route show table 52 | grep -c '^100.64.0.0/10') rule=$(ip rule | grep -c '100.64.0.0/10')"
echo "get_peer=$(ip route get 100.99.99.2 2>&1 | head -1)"
echo DONE
