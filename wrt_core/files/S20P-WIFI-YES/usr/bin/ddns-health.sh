#!/bin/sh
# ddns-health - compare the DDNS updater's last IP with the published DNS record.
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
# Notifies once per bad episode, then every 6h while still bad. All
# non-ok statuses are the same episode for alerting: ISP IPv6 prefix
# rotation makes the record flap provider-error -> dns-mismatch -> ok,
# and alerting on every status change spammed one webhook per flap.
CONF=ddns
STATE=/var/run/ddns-health
LOG=/var/log/ddns-health.log
RETRY_NOTIFY=21600

mkdir -p "$STATE"

log() {
	logger -t ddns-health "$*" 2>/dev/null || true
	echo "$(date '+%F %T') $*" >> "$LOG"
}

rotate() {
	[ -f "$LOG" ] && [ "$(wc -c < "$LOG" 2>/dev/null || echo 0)" -gt 262144 ] && mv -f "$LOG" "$LOG.1"
}

notify() {
	[ -x /usr/bin/notify.sh ] && /usr/bin/notify.sh WARN DDNS "$*" >/dev/null 2>&1
}

cfg() {
	uci -q get "$CONF.$1.$2" 2>/dev/null
}

rotate

for section in $(uci -q show "$CONF" 2>/dev/null | sed -n 's/^ddns\.\([^.]*\)=service$/\1/p'); do
	[ "$(cfg "$section" enabled)" = "1" ] || continue

	lookup=$(cfg "$section" lookup_host)
	[ -n "$lookup" ] || {
		log "$section no-lookup-host"
		continue
	}

	ipv6=$(cfg "$section" use_ipv6)
	ipfile="/var/run/ddns/$section.ip"
	errfile="/var/run/ddns/$section.err"
	ip=$(cat "$ipfile" 2>/dev/null | tr -d '\r\n')
	err=$(head -c 240 "$errfile" 2>/dev/null | tr '\r\n' ' ')
	# Prefer a fresh reading over the updater's cached .ip file: after a
	# reboot/prefix rotation the cache lags the real address and would
	# report a stale mismatch even though DNS already matches reality.
	ip_script=$(cfg "$section" ip_script)
	if [ -n "$ip_script" ] && [ -x "$ip_script" ]; then
		fresh_ip=$("$ip_script" 2>/dev/null | tr -d '\r\n')
		[ -n "$fresh_ip" ] && ip="$fresh_ip"
	fi

	if [ "$ipv6" = "1" ]; then
		answer=$(nslookup -type=AAAA "$lookup" 2>/dev/null)
	else
		answer=$(nslookup "$lookup" 2>/dev/null)
	fi

	addrs=$(printf '%s\n' "$answer" | awk '/^Address: /{print $2}' | grep -v '^100\.100\.100\.100$' | grep -v '^127\.0\.0\.1$' | grep -v '^::1$' | sort -u)
	dns_list=$(printf '%s' "$addrs" | tr '\n' ' ')

	if [ -n "$ip" ] && [ -n "$addrs" ] && printf '%s\n' "$addrs" | grep -qix "$ip"; then
		# Record already matches the current address; a leftover .err from a
		# transient failure during boot/rotation must not alarm.
		status="ok"
	elif [ -n "$err" ]; then
		status="provider-error"
	elif [ -z "$ip" ]; then
		pidfile="/var/run/ddns/$section.pid"
		if [ -s "$pidfile" ]; then
			age=$(( $(date +%s) - $(stat -c %Y "$pidfile" 2>/dev/null || echo 0) ))
			[ "$age" -lt 300 ] && {
				log "$section starting (no ip yet)"
				continue
			}
		fi
		status="no-ip"
	elif [ -z "$addrs" ]; then
		status="dns-empty"
	elif printf '%s\n' "$addrs" | grep -qix "$ip"; then
		status="ok"
	else
		status="dns-mismatch"
	fi

	now=$(date +%s)
	prev=$(cat "$STATE/$section.status" 2>/dev/null)
	last=$(cat "$STATE/$section.notify" 2>/dev/null)
	case "$last" in ''|*[!0-9]*) last=0 ;; esac
	echo "$status" > "$STATE/$section.status"

	if [ "$status" = "ok" ]; then
		[ "$prev" != "ok" ] && log "$section recovered ip=$ip dns=$dns_list"
		echo 0 > "$STATE/$section.notify"
	else
		log "$section $status ip=${ip:-none} dns=${dns_list:-none} err=${err:-none}"
		if [ -z "$prev" ] || [ "$prev" = "ok" ] || [ $((now - last)) -ge "$RETRY_NOTIFY" ]; then
			notify "$section $status; current=${ip:-none}; dns=${dns_list:-none}; err=${err:-none}"
			echo "$now" > "$STATE/$section.notify"
		fi
	fi
done
