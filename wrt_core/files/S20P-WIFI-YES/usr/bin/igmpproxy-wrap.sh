#!/bin/sh
# S20P: igmpproxy supervisor wrapper.
#
# igmpproxy 0.4 segfaults (rc=139) when short-lived downstream routes
# (SSDP/mDNS discovery groups) expire and their MFC deletion races the
# leave-group path. procd respawns it after 5s, which masked the crashes
# entirely. This wrapper records every exit code so the flapping stays
# visible, forwards TERM to the child, and caps its own log at 64KB.
LOG=/tmp/igmpproxy-exit.log

rotate() {
	[ -f "$LOG" ] || return 0
	[ "$(wc -c < "$LOG" 2>/dev/null || echo 0)" -lt 65536 ] && return 0
	tail -c 32768 "$LOG" > "$LOG.t" 2>/dev/null && mv "$LOG.t" "$LOG"
}

child=
on_term() {
	trap - TERM INT
	[ -n "$child" ] && kill -TERM "$child" 2>/dev/null
	wait "$child" 2>/dev/null
	rc=$?
	rotate
	echo "$(date '+%F %T') wrapper TERM forwarded, child rc=$rc" >> "$LOG" 2>/dev/null
	exit 143
}
trap on_term TERM INT

rotate
/usr/sbin/igmpproxy "$@" >> "$LOG" 2>&1 &
child=$!
echo "$(date '+%F %T') wrapper started pid=$child args=$*" >> "$LOG" 2>/dev/null
wait "$child"
rc=$?
rotate
echo "$(date '+%F %T') igmpproxy exited rc=$rc" >> "$LOG" 2>/dev/null
exit $rc
