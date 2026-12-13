#!/bin/sh
# 统一通知与记录链路 v3
# 用法:
#   notify.sh <LEVEL> <TAG> <MESSAGE>   LEVEL: INFO/WARN/CRIT
#   notify.sh --test [MESSAGE]          发送一条测试通知（绕过防抖）
#   notify.sh --flush                   重试队列中的失败通知
#
# 配置: /etc/notify.conf
#   WEBHOOK_URL=...                     必填，Webhook 地址
#   WEBHOOK_FORMAT=auto                 可选：auto|mattermost|slack|discord|feishu|
#                                       dingtalk|gotify|ntfy|generic
#   WEBHOOK_TEMPLATE=...                仅 generic：自定义 JSON/文本模板
#                                       占位符 {message} {message_json} {level}
#                                       {tag} {time} {host}
#   WEBHOOK_HEADERS=...                 可选：额外请求头，用 ';' 分隔
#   WEBHOOK_CONTENT_TYPE=...            可选：覆盖 Content-Type
#   GAP=900 GAP_CRIT=3600 QUEUE_MAX=50
#   QUEUE_RETRY_MAX=5 QUEUE_DEAD_MAX=50
#
# 本地记录: USB(/mnt/sd 或 /mnt/sda1) -> /opt/logs -> /tmp/logs
# 失败通知进入 notify-queue，由 cron 每 10 分钟重试。

CONF=/etc/notify.conf
WEBHOOK_URL=
WEBHOOK_FORMAT=auto
WEBHOOK_TEMPLATE=
WEBHOOK_HEADERS=
WEBHOOK_CONTENT_TYPE=
WEBHOOK_PROXY=
WEBHOOK_SECRET=
GAP=900
GAP_CRIT=3600
QUEUE_MAX=50
QUEUE_RETRY_MAX=5
QUEUE_DEAD_MAX=50
[ -f "$CONF" ] && . "$CONF"

case "$QUEUE_MAX" in ''|*[!0-9]*) QUEUE_MAX=50 ;; esac
[ "$QUEUE_MAX" -ge 1 ] && [ "$QUEUE_MAX" -le 500 ] || QUEUE_MAX=50
case "$QUEUE_RETRY_MAX" in ''|*[!0-9]*) QUEUE_RETRY_MAX=5 ;; esac
[ "$QUEUE_RETRY_MAX" -ge 1 ] && [ "$QUEUE_RETRY_MAX" -le 20 ] || QUEUE_RETRY_MAX=5
case "$QUEUE_DEAD_MAX" in ''|*[!0-9]*) QUEUE_DEAD_MAX=50 ;; esac
[ "$QUEUE_DEAD_MAX" -ge 1 ] && [ "$QUEUE_DEAD_MAX" -le 500 ] || QUEUE_DEAD_MAX=50

# ---- 本地记录目录：优先外置存储，其次 /opt，最后 tmpfs ----
D=
for mnt in /mnt/sd /mnt/sda1; do
	if [ -z "$D" ] && mountpoint -q "$mnt" 2>/dev/null && [ -w "$mnt" ]; then
		mkdir -p "$mnt/logs" 2>/dev/null && [ -w "$mnt/logs" ] && D="$mnt/logs"
	fi
done
if [ -z "$D" ] && mountpoint -q /opt 2>/dev/null && [ -w /opt ]; then
	mkdir -p /opt/logs 2>/dev/null && [ -w /opt/logs ] && D=/opt/logs
fi
[ -z "$D" ] && { D=/tmp/logs; mkdir -p "$D" 2>/dev/null; }
QUEUE_DIR="$D/notify-queue"
DEAD_DIR="$QUEUE_DIR/dead"
FLUSH_LOCK="$QUEUE_DIR/.flush.lock"
DELIVERY_LOCK="$D/.notify-delivery.lock"
mkdir -p "$QUEUE_DIR" 2>/dev/null

# Cap the local log (5 MB + one rotated file) so a long-running router
# cannot fill the USB stick with notification history.
if [ -f "$D/notify.log" ]; then
	sz=$(wc -c <"$D/notify.log" 2>/dev/null || echo 0)
	[ "$sz" -gt 5242880 ] && mv -f "$D/notify.log" "$D/notify.log.1"
fi

TS=$(date '+%F %T')
HOSTNAME=$(cat /proc/sys/kernel/hostname 2>/dev/null)

flatten() {
	printf '%s' "$1" | tr '\r\n\t' '   '
}

json_escape() {
	printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'
}

sed_repl() {
	printf '%s' "$1" | sed 's/[&\\|]/\\&/g'
}

hmac_b64() {
	# $1 = string to sign, $2 = secret
	command -v openssl >/dev/null 2>&1 || return 1
	printf '%s' "$1" | openssl dgst -sha256 -hmac "$2" -binary 2>/dev/null | openssl base64 -A
}

urlencode_b64() {
	# base64 -> URL-safe query value (+ / = must be percent-encoded)
	printf '%s' "$1" | sed 's/+/%2B/g; s|/|%2F|g; s/=/ %3D/g' | tr -d ' '
}

detect_format() {
	case "$WEBHOOK_URL" in
		*hooks.slack.com*) echo slack ;;
		*discord.com/api/webhooks*|*discordapp.com/api/webhooks*) echo discord ;;
		*open.feishu.cn*|*larksuite.com*) echo feishu ;;
		*oapi.dingtalk.com*) echo dingtalk ;;
		*ntfy.sh*|*/ntfy/*) echo ntfy ;;
		*gotify*|*\/message\?token=*) echo gotify ;;
		*/hooks/*) echo mattermost ;;
		*) echo generic ;;
	esac
}

build_body() {
	local msg="$1" esc esc_title tpl fmt
	POST_URL=$WEBHOOK_URL
	esc=$(json_escape "$msg")
	esc_title=$(json_escape "$LEVEL $TAG")
	fmt=$WEBHOOK_FORMAT
	[ -n "$fmt" ] || fmt=auto
	[ "$fmt" = auto ] && fmt=$(detect_format)
	FMT=$fmt

	CTYPE=${WEBHOOK_CONTENT_TYPE:-application/json}
	case "$fmt" in
		mattermost|slack)
			BODY=$(printf '{"text":"%s"}' "$esc")
			;;
		discord)
			BODY=$(printf '{"content":"%s"}' "$esc")
			;;
		feishu)
			if [ -n "$WEBHOOK_SECRET" ]; then
				local ts sign
				ts=$(date +%s)
				sign=$(hmac_b64 "$(printf '%s\n%s' "$ts" "$WEBHOOK_SECRET")" "$WEBHOOK_SECRET") || return 1
				BODY=$(printf '{"timestamp":"%s","sign":"%s","msg_type":"text","content":{"text":"%s"}}' "$ts" "$sign" "$esc")
			else
				BODY=$(printf '{"msg_type":"text","content":{"text":"%s"}}' "$esc")
			fi
			;;
		dingtalk)
			if [ -n "$WEBHOOK_SECRET" ]; then
				local ts sign enc sep
				ts=$(($(date +%s) * 1000))
				sign=$(hmac_b64 "$(printf '%s\n%s' "$ts" "$WEBHOOK_SECRET")" "$WEBHOOK_SECRET") || return 1
				enc=$(urlencode_b64 "$sign")
				case "$POST_URL" in
					*\?*) sep='&' ;;
					*) sep='?' ;;
				esac
				POST_URL="${POST_URL}${sep}timestamp=${ts}&sign=${enc}"
			fi
			BODY=$(printf '{"msgtype":"text","text":{"content":"%s"}}' "$esc")
			;;
		gotify)
			BODY=$(printf '{"title":"%s","message":"%s"}' "$esc_title" "$esc")
			;;
		ntfy)
			BODY=$msg
			CTYPE=${WEBHOOK_CONTENT_TYPE:-text/plain}
			;;
		generic|*)
			tpl=${WEBHOOK_TEMPLATE:-'{"text":"{message_json}"}'}
			BODY=$(printf '%s' "$tpl" | \
				sed -e "s|{message_json}|$(sed_repl "$esc")|g" \
				    -e "s|{message}|$(sed_repl "$msg")|g" \
				    -e "s|{level}|$(sed_repl "$LEVEL")|g" \
				    -e "s|{tag}|$(sed_repl "$TAG")|g" \
				    -e "s|{time}|$(sed_repl "$TS")|g" \
				    -e "s|{host}|$(sed_repl "$HOSTNAME")|g")
			;;
	esac
}

post_one_locked() {
	local msg="$1" h
	msg=$(flatten "$msg")
	if ! build_body "$msg"; then
		CODE="sign-error"
		return 1
	fi

	set -- -sS -m 10 -o /tmp/notify.resp.$$ -w '%{http_code}'
	if [ -n "$WEBHOOK_HEADERS" ]; then
		OLDIFS=$IFS
		IFS=';'
		for h in $WEBHOOK_HEADERS; do
			[ -n "$h" ] && set -- "$@" -H "$h"
		done
		IFS=$OLDIFS
	fi

	[ -n "$WEBHOOK_PROXY" ] && set -- "$@" -x "$WEBHOOK_PROXY"
	CODE=$(curl "$@" -X POST -H "Content-Type: $CTYPE" \
		--data-binary "$BODY" "$POST_URL" 2>/dev/null)
	RESP=$(head -c 300 /tmp/notify.resp.$$ 2>/dev/null | tr '\r\n' '  ')
	case "$CODE" in
		2??)
			# Many providers return HTTP 200 with an error body
			# (DingTalk errcode, Feishu code, Slack ok=false, ...).
			if printf '%s' "$RESP" | grep -qiE '"errcode"[[:space:]]*:[[:space:]]*[1-9]|"code"[[:space:]]*:[[:space:]]*[1-9]|"ok"[[:space:]]*:[[:space:]]*false|"success"[[:space:]]*:[[:space:]]*false'; then
				CODE="2xx-body-error"
				rm -f /tmp/notify.resp.$$
				return 1
			fi
			rm -f /tmp/notify.resp.$$
			return 0
			;;
		*) rm -f /tmp/notify.resp.$$; return 1 ;;
	esac
}

post_one() {
	local rc
	exec 7>"$DELIVERY_LOCK" 2>/dev/null || { CODE="lock-error"; RESP=""; return 1; }
	if command -v flock >/dev/null 2>&1; then
		flock 7 || { CODE="lock-error"; RESP=""; exec 7>&-; return 1; }
	fi
	post_one_locked "$1"
	rc=$?
	if command -v flock >/dev/null 2>&1; then
		flock -u 7
	fi
	exec 7>&-
	return "$rc"
}

enqueue_one() {
	local h f count tmp
	h=$(printf '%s' "$1" | md5sum | cut -c1-12)
	f="$QUEUE_DIR/$h.msg"
	if [ ! -f "$f" ]; then
		tmp="$f.tmp.$$"
		printf '%s\n' "$1" >"$tmp" && mv -f "$tmp" "$f"
	fi
	count=$(ls -1 "$QUEUE_DIR"/*.msg 2>/dev/null | wc -l)
	if [ "$count" -gt "$QUEUE_MAX" ]; then
		ls -1t "$QUEUE_DIR"/*.msg 2>/dev/null | tail -n +$((QUEUE_MAX + 1)) | while read -r old; do
			rm -f "$old" "$old.retry"
		done
	fi
}

prune_dead_letters() {
	local count excess old
	mkdir -p "$DEAD_DIR" 2>/dev/null || return 0
	count=$(ls -1 "$DEAD_DIR"/*.msg 2>/dev/null | wc -l)
	[ "$count" -gt "$QUEUE_DEAD_MAX" ] || return 0
	excess=$((count - QUEUE_DEAD_MAX))
	ls -1tr "$DEAD_DIR"/*.msg 2>/dev/null | head -n "$excess" | while read -r old; do
		rm -f "$old" "$old.retry"
	done
}

record_queue_failure() {
	local f="$1" line="$2" attempts=0 tmp
	[ -f "$f.retry" ] && read -r attempts <"$f.retry"
	case "$attempts" in ''|*[!0-9]*) attempts=0 ;; esac
	attempts=$((attempts + 1))
	if [ "$attempts" -ge "$QUEUE_RETRY_MAX" ]; then
		if mkdir -p "$DEAD_DIR" 2>/dev/null && mv -f "$f" "$DEAD_DIR/$(basename "$f")" 2>/dev/null; then
			rm -f "$f.retry"
			prune_dead_letters
			echo "$TS [NOTIFY-QUEUE] dead-letter after $attempts attempts format=$FMT webhook=$CODE: $line" >>"$D/notify.log"
		else
			echo "$TS [NOTIFY-QUEUE] dead-letter failed format=$FMT webhook=$CODE: $line" >>"$D/notify.log"
		fi
	else
		tmp="$f.retry.tmp.$$"
		printf '%s\n' "$attempts" >"$tmp" && mv -f "$tmp" "$f.retry"
		echo "$TS [NOTIFY-QUEUE] still failing attempt=$attempts/$QUEUE_RETRY_MAX webhook=$CODE format=$FMT resp=$RESP" >>"$D/notify.log"
	fi
}

flush_queue() {
	[ -n "$WEBHOOK_URL" ] || return 0
	local f line
	exec 8>"$FLUSH_LOCK" 2>/dev/null || return 0
	if command -v flock >/dev/null 2>&1; then
		flock -n 8 || { exec 8>&-; return 0; }
	fi

	# Oldest first, but a poison message is retried and dead-lettered without
	# preventing newer notifications from being attempted in the same pass.
	for f in $(ls -1tr "$QUEUE_DIR"/*.msg 2>/dev/null); do
		[ -f "$f" ] || continue
		line=$(cat "$f" 2>/dev/null)
		if [ -z "$line" ]; then
			CODE="empty-message"
			RESP=""
			FMT="$WEBHOOK_FORMAT"
			record_queue_failure "$f" "$line"
		elif post_one "$line"; then
			rm -f "$f" "$f.retry"
			echo "$TS [NOTIFY-QUEUE] delivered format=$FMT: $line" >>"$D/notify.log"
		else
			record_queue_failure "$f" "$line"
		fi
	done

	if command -v flock >/dev/null 2>&1; then
		flock -u 8
	fi
	exec 8>&-
	return 0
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
	if [ "${1:-}" = "--test" ]; then
		echo "WEBHOOK_URL empty" >&2
		exit 2
	fi
	exit 0
fi

if post_one "$LINE"; then
	echo "$TS [NOTIFY-OK] webhook=$CODE format=$FMT tag=$TAG" >>"$D/notify.log"
	[ "${1:-}" = "--test" ] && echo "notify test: HTTP $CODE format=$FMT"
	# A successful send is a good moment to drain older failures.
	flush_queue
else
	echo "$TS [NOTIFY-FAIL] webhook=$CODE format=$FMT tag=$TAG resp=$RESP queued" >>"$D/notify.log"
	enqueue_one "$LINE"
	if [ "${1:-}" = "--test" ]; then
		echo "notify test failed: HTTP $CODE format=$FMT" >&2
		exit 1
	fi
fi
exit 0
