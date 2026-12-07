#!/bin/sh
# 统一通知与记录链路 v2
# 用法:
#   notify.sh <LEVEL> <TAG> <MESSAGE>   LEVEL: INFO/WARN/CRIT
#   notify.sh --test [MESSAGE]          发送一条测试通知（绕过防抖）
#   notify.sh --flush                   重试队列中的失败通知
# 配置: /etc/notify.conf -> WEBHOOK_URL, GAP, GAP_CRIT
# 本地记录: USB(/mnt/sd/logs) -> /opt/logs -> /tmp/logs
# 失败通知进入 notify-queue，由 cron 每 10 分钟重试。

CONF=/etc/notify.conf
WEBHOOK_URL=
GAP=900
GAP_CRIT=3600
QUEUE_MAX=50
[ -f "$CONF" ] && . "$CONF"

# ---- 本地记录目录：三级回退 ----
D=
if mountpoint -q /mnt/sd 2>/dev/null && [ -w /mnt/sd ]; then
	mkdir -p /mnt/sd/logs 2>/dev/null && [ -w /mnt/sd/logs ] && D=/mnt/sd/logs
fi
if [ -z "$D" ] && mountpoint -q /opt 2>/dev/null && [ -w /opt ]; then
	mkdir -p /opt/logs 2>/dev/null && [ -w /opt/logs ] && D=/opt/logs
fi
[ -z "$D" ] && { D=/tmp/logs; mkdir -p "$D" 2>/dev/null; }
QUEUE_DIR="$D/notify-queue"
mkdir -p "$QUEUE_DIR" 2>/dev/null

TS=$(date '+%F %T')

json_escape() {
	printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g' | tr '\n' ' '
}

post_one() {
	local body
	body=$(printf '{"text":"%s"}' "$(json_escape "$1")")
	CODE=$(curl -sS -m 10 -o /tmp/notify.resp.$$ -w '%{http_code}' \
		-X POST -H 'Content-Type: application/json' -d "$body" "$WEBHOOK_URL" 2>/dev/null)
	case "$CODE" in
		2??) rm -f /tmp/notify.resp.$$; return 0 ;;
		*) rm -f /tmp/notify.resp.$$; return 1 ;;
	esac
}

enqueue_one() {
	local h f count
	h=$(printf '%s' "$1" | md5sum | cut -c1-12)
	f="$QUEUE_DIR/$h.msg"
	[ -f "$f" ] || printf '%s\n' "$1" >"$f"
	count=$(ls -1 "$QUEUE_DIR"/*.msg 2>/dev/null | wc -l)
	if [ "$count" -gt "$QUEUE_MAX" ]; then
		ls -1t "$QUEUE_DIR"/*.msg 2>/dev/null | tail -n +$((QUEUE_MAX + 1)) | while read -r old; do
			rm -f "$old"
		done
	fi
}

flush_queue() {
	[ -n "$WEBHOOK_URL" ] || return 0
	for f in "$QUEUE_DIR"/*.msg; do
		[ -f "$f" ] || continue
		line=$(cat "$f")
		if post_one "$line"; then
			rm -f "$f"
			echo "$TS [NOTIFY-QUEUE] delivered: $line" >>"$D/notify.log"
		else
			echo "$TS [NOTIFY-QUEUE] still failing webhook=$CODE" >>"$D/notify.log"
			break
		fi
	done
}

case "${1:-}" in
	--flush)
		flush_queue
		exit 0
		;;
	--test)
		LEVEL=WARN
		TAG=TEST
		MSG=${2:-"S20P 通知自检 $TS"}
		;;
	*)
		LEVEL=$(echo "${1:-INFO}" | tr 'a-z' 'A-Z')
		TAG=${2:-general}
		MSG=${3:-}
		;;
esac

[ -z "$MSG" ] && exit 0
LINE="$TS [$LEVEL][$TAG] $MSG"
echo "$LINE" >>"$D/notify.log"

# INFO 只记录，不推送
[ "$LEVEL" = "INFO" ] && exit 0

# 测试通知绕过防抖
if [ "${1:-}" != "--test" ]; then
	if [ "$LEVEL" = "CRIT" ]; then WIN=$GAP_CRIT; else WIN=$GAP; fi
	H=$(printf '%s' "$MSG" | md5sum | cut -c1-12)
	F=/tmp/notify.$TAG
	NOW=$(date +%s)
	if [ -f "$F" ]; then
		OH=$(awk 'NR==1{print $1}' "$F" 2>/dev/null)
		OT=$(awk 'NR==1{print $2}' "$F" 2>/dev/null)
		if [ "$OH" = "$H" ] && [ -n "$OT" ] && [ $((NOW - OT)) -lt "$WIN" ]; then
			exit 0
		fi
	fi
	echo "$H $NOW" >"$F"
fi

if [ -z "$WEBHOOK_URL" ]; then
	echo "$TS [NOTIFY-NOCONF] webhook URL empty tag=$TAG" >>"$D/notify.log"
	[ "${1:-}" = "--test" ] && echo "WEBHOOK_URL empty" >&2
	exit 0
fi

if post_one "$LINE"; then
	echo "$TS [NOTIFY-OK] webhook=$CODE tag=$TAG" >>"$D/notify.log"
	[ "${1:-}" = "--test" ] && echo "notify test: HTTP $CODE"
	# A successful send is a good moment to drain older failures.
	flush_queue
else
	echo "$TS [NOTIFY-FAIL] webhook=$CODE tag=$TAG queued" >>"$D/notify.log"
	enqueue_one "$LINE"
	[ "${1:-}" = "--test" ] && echo "notify test failed: HTTP $CODE" >&2
fi
exit 0
