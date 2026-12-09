#!/bin/sh
# openclash-guard - snapshot changed OpenClash configs and report fatal start/config errors.
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
# Usage: openclash-guard.sh [--dry-run]
DRY=0
[ "$1" = "--dry-run" ] && DRY=1

CONF_DIR=/etc/openclash
BACKUP_DIR=/etc/openclash/backups
STATE=/var/run/openclash-guard
LOG=/var/log/openclash-guard.log
KEEP=10
mkdir -p "$STATE" "$BACKUP_DIR"

log() {
	logger -t openclash-guard "$*" 2>/dev/null || true
	echo "$(date '+%F %T') $*" >> "$LOG"
}

rotate() {
	[ -f "$LOG" ] && [ "$(wc -c < "$LOG" 2>/dev/null || echo 0)" -gt 262144 ] && mv -f "$LOG" "$LOG.1"
}

notify() {
	[ "$DRY" = "1" ] && return 0
	[ -x /usr/bin/notify.sh ] && /usr/bin/notify.sh "$1" OPENCLASH "$2" >/dev/null 2>&1
}

rotate

files=$(find "$CONF_DIR" -maxdepth 2 -type f \( -name '*.yaml' -o -name '*.yml' \) ! -path "$BACKUP_DIR/*" 2>/dev/null | sort)
if [ -n "$files" ]; then
	hash=$(
		{
			for f in $files; do sha256sum "$f" 2>/dev/null; done
			sha256sum /etc/config/openclash 2>/dev/null
		} | sha256sum | awk '{print $1}'
	)
	prev=$(cat "$STATE/config.sha" 2>/dev/null)

	if [ -n "$hash" ] && [ "$hash" != "$prev" ]; then
		ts=$(date +%Y%m%d-%H%M%S)
		dest="$BACKUP_DIR/$ts"
		mkdir -p "$dest"
		tar -czf "$dest/openclash-config.tar.gz" -C "$CONF_DIR" 519-v2.yaml config 2>/dev/null || true
		[ -f /etc/config/openclash ] && cp -f /etc/config/openclash "$dest/openclash.uci"
		echo "$hash" > "$STATE/config.sha"
		log "config snapshot $ts"
		ls -1dt "$BACKUP_DIR"/* 2>/dev/null | tail -n +$((KEEP + 1)) | while read -r old; do rm -rf "$old"; done
	fi
fi

bad=""
for f in /tmp/openclash.log /tmp/openclash_start.log; do
	[ -f "$f" ] || continue
	hit=$(tail -200 "$f" 2>/dev/null | grep -Ei 'configuration file .* test failed|OpenClash Start Failed|core.*failed|panic|fatal' | tail -3)
	[ -n "$hit" ] && bad="$bad$f: $hit; "
done

if [ -n "$bad" ]; then
	badhash=$(printf '%s' "$bad" | sha256sum | awk '{print $1}')
	prevbad=$(cat "$STATE/bad.sha" 2>/dev/null)
	echo "$badhash" > "$STATE/bad.sha"
	log "fatal log: $bad"
	if [ "$prevbad" != "$badhash" ] || [ "$DRY" = "1" ]; then
		notify CRIT "OpenClash fatal error: $bad"
	fi
fi

if ! pidof clash >/dev/null 2>&1; then
	log "OpenClash core not running (service-watchdog will handle restart)"
fi
