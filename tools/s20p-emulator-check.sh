#!/bin/bash
# S20P emulator smoke test. Run from the host; the emulator forwards SSH to
# 127.0.0.1:28022 (preset clx-s20p-artifact, -l user).
set -u

HOST=${HOST:-127.0.0.1}
PORT=${PORT:-28022}
SSH=(ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=5 -p "$PORT" "root@$HOST")
PASS=0
FAIL=0
FAILED=()

run() { "${SSH[@]}" "$1" 2>/dev/null; }

check() {
	local name=$1 cmd=$2 expect=${3:-}
	local out rc
	out=$(run "$cmd")
	rc=$?
	if [ "$rc" -ne 0 ]; then
		FAIL=$((FAIL + 1)); FAILED+=("$name (rc=$rc)")
		printf 'FAIL %-28s %s\n' "$name" "rc=$rc"
		return
	fi
	if [ -n "$expect" ] && ! printf '%s' "$out" | grep -qE "$expect"; then
		FAIL=$((FAIL + 1)); FAILED+=("$name (got: $(printf '%s' "$out" | head -1))")
		printf 'FAIL %-28s %s\n' "$name" "$(printf '%s' "$out" | head -1)"
		return
	fi
	PASS=$((PASS + 1))
	printf 'PASS %-28s %s\n' "$name" "$(printf '%s' "$out" | head -1)"
}

echo "== S20P emulator smoke test =="
check "ssh" "echo ok" '^ok$'
check "kernel" "uname -r" '^6\.18\.'
check "board" "ubus call system board | jsonfilter -e '@.model'" 'S20P|Super Gateway'
check "br-lan" "ip -4 addr show br-lan | grep -oE '192\\.168\\.(1|100)\\.1'" '192\.168\.(1|100)\.1'
check "version-stamp" "sed -n \"s/^VERSION='\\(.*\\)'/\\1/p\" /etc/s20p-release | head -1" '^v[0-9]+\.[0-9]+\.[0-9]+$'
check "package-zram-swap" "apk info -e zram-swap && echo yes" '^yes$'
check "no-axonhub" "apk info -e axonhub 2>/dev/null || echo absent" '^absent$'
check "fastnet-card-registered" "test -f /usr/share/quickstart/cards.d/fastnet.json && echo yes" '^yes$'
check "docker-default-off" "uci -q get dockerd.globals.auto_start" '^0$'
check "default-route" "ip route show default" 'dev eth1|10\.0\.2\.2'
check "luci" "curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1/" '^200$'
check "wan-egress" "curl -m 8 -s -o /dev/null -w '%{http_code}' http://www.baidu.com" '^[23][0-9][0-9]$'
check "package-quickstart" "apk info -e quickstart && echo yes" '^yes$'
check "package-netpolicy" "apk info -e quickstart-netpolicy && echo yes" '^yes$'
check "package-python3" "apk info -e python3 && echo yes" '^yes$'
check "package-smartmontools" "apk info -e smartmontools && echo yes" '^yes$'
check "package-tailscale" "apk info -e tailscale && echo yes" '^yes$'
check "package-nlbwmon" "apk info -e nlbwmon && echo yes" '^yes$'
check "package-igmpproxy-absent" "apk info -e igmpproxy 2>/dev/null && echo yes || echo no" '^no$'
check "package-curl" "apk info -e curl && echo yes" '^yes$'
check "no-mwan3" "apk info -e mwan3 2>/dev/null || echo absent" '^absent$'
check "no-stale-wanb" "test ! -e /etc/hotplug.d/iface/99-wanb-mwan3-route && echo absent" '^absent$'
for f in iptvguard.sh netguard.sh notify.sh ts-route-fix channel_sync.py epg_update.sh iptvcheck.sh logdir safereboot.sh temp-alert.sh wan_diag.sh usb-mode; do
	check "file-$f" "test -x /usr/bin/$f && echo yes" '^yes$'
done
for f in iptv-private usb-mode ysp-live; do
	check "init-$f" "test -x /etc/init.d/$f && echo yes" '^yes$'
done
check "m3u" "test -f /www/iptv/iptv.m3u && echo yes" '^yes$'
check "cron-iptvguard" "grep -q iptvguard /etc/crontabs/root && echo yes" '^yes$'
check "cron-notify-flush" "grep -q 'notify.sh --flush' /etc/crontabs/root && echo yes" '^yes$'
check "rc-local" "grep -q iptvguard /etc/rc.local && echo yes" '^yes$'
check "notify-example" "test -f /etc/notify.conf.example && echo yes" '^yes$'
check "notify-ui" "test -f /www/luci-static/resources/view/notify.js && test -f /usr/share/luci/menu.d/luci-app-notify.json && echo yes" '^yes$'
check "usb-ui" "test -f /www/luci-static/resources/view/usb-mode.js && test -f /usr/share/luci/menu.d/luci-app-usb-mode.json && echo yes" '^yes$'
check "taskplan-status" "/etc/init.d/taskplan status" '^(running|disabled)$'
check "usb-mode-status" "/usr/bin/usb-mode status" 'mode=usb3|mode=usb2'
check "nlbwmon-periods" "/usr/libexec/nlbwmon-action periods" 'periods'
check "quickstart-cards" "ls /usr/share/quickstart/cards.d" 'reachability|tailscale'
check "igmpproxy-absent" "pidof igmpproxy >/dev/null && echo running || echo absent" '^absent$'
check "tailscale-guard" "/etc/init.d/tailscale-route-guard status 2>&1 | head -1" 'running'
check "fastnet-running" "pidof FastNet >/dev/null && echo running" '^running$'
check "no-usb-offline" "dmesg | grep -c 'device offline' || true" '^0$'

echo
echo "PASS=$PASS FAIL=$FAIL"
if [ "$FAIL" -gt 0 ]; then
	printf 'failed: %s\n' "${FAILED[*]}"
	exit 1
fi
