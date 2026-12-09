#!/bin/sh
# service-watchdog - keep the small set of services we actually rely on alive.
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
# Usage: service-watchdog.sh [--dry-run]
DRY=0
[ "$1" = "--dry-run" ] && DRY=1

STATE=/var/run/service-watchdog
LOG=/var/log/service-watchdog.log
RESTART_GAP=1800
mkdir -p "$STATE"

log() {
	logger -t service-watchdog "$*" 2>/dev/null || true
	echo "$(date '+%F %T') $*" >> "$LOG"
}

rotate() {
	[ -f "$LOG" ] && [ "$(wc -c < "$LOG" 2>/dev/null || echo 0)" -gt 262144 ] && mv -f "$LOG" "$LOG.1"
}

notify() {
	[ -x /usr/bin/notify.sh ] && /usr/bin/notify.sh "$1" WATCHDOG "$2" >/dev/null 2>&1
}

set_status() {
	echo "$2" > "$STATE/$1.status"
}

can_restart() {
	now=$(date +%s)
	last=$(cat "$STATE/$1.last" 2>/dev/null)
	case "$last" in ''|*[!0-9]*) last=0 ;; esac
	[ $((now - last)) -ge "$RESTART_GAP" ] || return 1
	echo "$now" > "$STATE/$1.last"
	return 0
}

restart_service() {
	name="$1"
	init="$2"
	wait_s="$3"
	if [ "$DRY" = "1" ]; then
		log "$name down (dry-run, would restart)"
		echo "$name: down (dry-run)"
		return 1
	fi
	if ! can_restart "$name"; then
		log "$name down, restart rate-limited"
		echo "$name: down (restart rate-limited)"
		notify WARN "$name down; restart rate-limited"
		return 1
	fi
	log "$name down, restarting via /etc/init.d/$init"
	notify WARN "$name down; restarting"
	/etc/init.d/"$init" restart >/dev/null 2>&1
	sleep "$wait_s"
}

check_pid() {
	name="$1"
	pattern="$2"
	init="$3"
	wait_s="$4"

	if pidof "$pattern" >/dev/null 2>&1; then
		set_status "$name" ok
		[ "$DRY" = "1" ] && echo "$name: ok"
		return 0
	fi

	set_status "$name" down
	restart_service "$name" "$init" "$wait_s" || return 1
	if pidof "$pattern" >/dev/null 2>&1; then
		set_status "$name" ok
		log "$name recovered"
		[ "$DRY" = "1" ] || notify INFO "$name recovered"
		[ "$DRY" = "1" ] && echo "$name: recovered"
		return 0
	fi
	log "$name still down after restart"
	[ "$DRY" = "1" ] || notify CRIT "$name still down after restart"
	[ "$DRY" = "1" ] && echo "$name: still down"
	return 1
}

check_tailscale() {
	if [ "$DRY" = "1" ]; then
		echo "tailscale: $(tailscale status --json 2>/dev/null | jsonfilter -e '@.BackendState' 2>/dev/null || echo unknown)"
		return 0
	fi

	state=$(tailscale status --json 2>/dev/null | jsonfilter -e '@.BackendState' 2>/dev/null)
	if [ "$state" = "Running" ] && pidof tailscaled >/dev/null 2>&1; then
		set_status tailscale ok
		return 0
	fi
	if [ "$state" = "NeedsLogin" ]; then
		set_status tailscale needs-login
		log "tailscale needs login"
		notify CRIT "tailscale needs login (open LuCI/Tailscale)"
		return 1
	fi

	set_status tailscale down
	restart_service tailscale tailscale 8 || return 1
	state=$(tailscale status --json 2>/dev/null | jsonfilter -e '@.BackendState' 2>/dev/null)
	if [ "$state" = "Running" ] && pidof tailscaled >/dev/null 2>&1; then
		set_status tailscale ok
		log "tailscale recovered"
		notify INFO "tailscale recovered"
		return 0
	fi
	log "tailscale still down (state=${state:-unknown})"
	notify CRIT "tailscale still down (state=${state:-unknown})"
	return 1
}

check_scriptmgr() {
	if [ -x /usr/bin/scriptmgr ] && [ -L /etc/rc.d/S99scriptmgr ]; then
		set_status scriptmgr ok
		[ "$DRY" = "1" ] && echo "scriptmgr: ok"
		return 0
	fi
	set_status scriptmgr down
	log "scriptmgr not enabled"
	if [ "$DRY" = "1" ]; then
		echo "scriptmgr: down (dry-run)"
		return 1
	fi
	notify WARN "scriptmgr not enabled; enabling"
	/etc/init.d/scriptmgr enable >/dev/null 2>&1
	/etc/init.d/scriptmgr reload >/dev/null 2>&1
	if [ -L /etc/rc.d/S99scriptmgr ]; then
		set_status scriptmgr ok
		log "scriptmgr enabled"
		notify INFO "scriptmgr enabled"
	else
		notify CRIT "scriptmgr still disabled"
	fi
}

check_wol() {
	if command -v etherwake >/dev/null 2>&1 && timeout 5 ubus list 2>/dev/null | grep -qx 'luci.wol'; then
		set_status wol ok
		[ "$DRY" = "1" ] && echo "wol: ok"
		return 0
	fi
	set_status wol down
	log "standard WOL missing (etherwake or luci.wol)"
	[ "$DRY" = "1" ] && echo "wol: missing"
	[ "$DRY" = "1" ] || notify WARN "standard WOL missing (etherwake/luci.wol)"
	return 1
}

rotate

check_tailscale
check_pid frps frps frps 2
check_pid ttyd ttyd ttyd 2
check_pid openclash clash openclash 12
check_scriptmgr
check_pid cron crond cron 2
check_wol
