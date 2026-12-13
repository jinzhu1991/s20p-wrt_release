#!/bin/sh
# Shared maintenance lock for backup, restore, USB mode changes and reboot.
MAINT_LOCK="${MAINT_LOCK:-/var/run/router-maintenance.lock}"

maintenance_acquire() {
	local oldpid
	if mkdir "$MAINT_LOCK" 2>/dev/null; then
		printf '%s\n' "$$" >"$MAINT_LOCK/pid"
		return 0
	fi
	oldpid=$(cat "$MAINT_LOCK/pid" 2>/dev/null)
	case "$oldpid" in
		''|*[!0-9]*)
			sleep 1
			oldpid=$(cat "$MAINT_LOCK/pid" 2>/dev/null)
			;;
	esac
	case "$oldpid" in
		''|*[!0-9]*) ;;
		*)
			if kill -0 "$oldpid" 2>/dev/null; then
				return 1
			fi
			;;
	esac
	rm -rf "$MAINT_LOCK"
	mkdir "$MAINT_LOCK" 2>/dev/null || return 1
	printf '%s\n' "$$" >"$MAINT_LOCK/pid"
}

maintenance_wait() {
	local count
	count=0
	while [ "$count" -lt 60 ]; do
		maintenance_acquire && return 0
		sleep 10
		count=$((count + 1))
	done
	return 1
}

maintenance_release() {
	local owner
	[ -d "$MAINT_LOCK" ] || return 0
	owner=$(cat "$MAINT_LOCK/pid" 2>/dev/null)
	[ "$owner" = "$$" ] && rm -rf "$MAINT_LOCK"
	return 0
}

CRON_LOCK="${CRON_LOCK:-/var/run/crontab-write.lock}"

cron_acquire() {
	local count oldpid
	count=0
	while [ "$count" -lt 30 ]; do
		if mkdir "$CRON_LOCK" 2>/dev/null; then
			printf '%s\n' "$$" >"$CRON_LOCK/pid"
			return 0
		fi
		oldpid=$(cat "$CRON_LOCK/pid" 2>/dev/null)
		case "$oldpid" in
			''|*[!0-9]*)
				sleep 1
				oldpid=$(cat "$CRON_LOCK/pid" 2>/dev/null)
				;;
		esac
		case "$oldpid" in
			''|*[!0-9]*) ;;
			*)
				if kill -0 "$oldpid" 2>/dev/null; then
					sleep 1
					count=$((count + 1))
					continue
				fi
				;;
		esac
		rm -rf "$CRON_LOCK"
	done
	return 1
}

cron_release() {
	local owner
	[ -d "$CRON_LOCK" ] || return 0
	owner=$(cat "$CRON_LOCK/pid" 2>/dev/null)
	[ "$owner" = "$$" ] && rm -rf "$CRON_LOCK"
	return 0
}
