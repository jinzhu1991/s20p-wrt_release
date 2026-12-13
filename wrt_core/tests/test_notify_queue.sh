#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
SRC="$ROOT/wrt_core/files/S20P-WIFI-YES/usr/bin/notify.sh"
test_dir=$(mktemp -d)
trap 'rm -rf -- "$test_dir"' EXIT
mkdir -p "$test_dir/bin"

cat >"$test_dir/bin/mountpoint" <<'EOF'
#!/bin/sh
exit 1
EOF
cat >"$test_dir/bin/curl" <<'EOF'
#!/bin/sh
body= outfile= url=
while [ $# -gt 0 ]; do
	case "$1" in
		--data-binary) body=$2; shift 2 ;;
		-o) outfile=$2; shift 2 ;;
		*) url=$1; shift ;;
	esac
done
printf '%s\n' "$body" >>"$TEST_CURL_LOG"
[ -z "${TEST_CURL_SLEEP:-}" ] || sleep "$TEST_CURL_SLEEP"
if [ "${TEST_POISON:-0}" = 1 ] && printf '%s' "$body" | grep -q poison; then
	code=500
	printf '{"errcode":1}\n' >"$outfile"
else
	code=${TEST_CURL_CODE:-200}
	printf '{}\n' >"$outfile"
fi
printf '%s' "$code"
EOF
chmod +x "$test_dir/bin/"*

sed \
	-e "s|/etc/notify.conf|$test_dir/notify.conf|g" \
	-e "s|/tmp/notify.resp\.|$test_dir/notify.resp.|g" \
	-e "s|/tmp/notify\.|$test_dir/notify.|g" \
	-e "s|/tmp/logs|$test_dir/logs|g" \
	"$SRC" >"$test_dir/bin/notify.sh"

write_conf() {
	cat >"$test_dir/notify.conf" <<EOF
WEBHOOK_URL='${1-http://hook.example}'
WEBHOOK_FORMAT=generic
QUEUE_MAX=${2:-10}
QUEUE_RETRY_MAX=${3:-5}
QUEUE_DEAD_MAX=${4:-5}
EOF
}
reset_queue() {
	rm -rf "$test_dir/logs"
	mkdir -p "$test_dir/logs/notify-queue"
	rm -f "$test_dir/curl.log"
	find "$test_dir" -maxdepth 1 -type f -name 'notify.*' ! -name 'notify.conf' -delete
}
run_notify() {
	PATH="$test_dir/bin:$PATH" TEST_CURL_LOG="$test_dir/curl.log" \
		TEST_CURL_CODE="${TEST_CURL_CODE:-200}" TEST_CURL_SLEEP="${TEST_CURL_SLEEP:-}" \
		TEST_POISON="${TEST_POISON:-0}" sh "$test_dir/bin/notify.sh" "$@"
}

write_conf
reset_queue
set +e
TEST_CURL_CODE=500 run_notify --test 'failure-test'
rc=$?
set -e
[ "$rc" -eq 1 ]
[ "$(find "$test_dir/logs/notify-queue" -name '*.msg' | wc -l)" -eq 1 ]
echo 'PASS: notify --test keeps its nonzero failure exit and queues the message'

write_conf ''
reset_queue
set +e
run_notify --test 'no-webhook'
rc=$?
set -e
[ "$rc" -eq 2 ]
echo 'PASS: notify --test still fails when no webhook is configured'

write_conf http://hook.example 10 1 5
reset_queue
printf 'poison-message\n' >"$test_dir/logs/notify-queue/aaa.msg"
printf 'newer-message\n' >"$test_dir/logs/notify-queue/bbb.msg"
touch -d '2 minutes ago' "$test_dir/logs/notify-queue/aaa.msg"
TEST_POISON=1 run_notify --flush
[ -f "$test_dir/logs/notify-queue/dead/aaa.msg" ]
[ ! -e "$test_dir/logs/notify-queue/bbb.msg" ]
[ "$(wc -l <"$test_dir/curl.log")" -eq 2 ]
echo 'PASS: a poison message is dead-lettered without blocking newer notifications'

write_conf http://hook.example 10 2 5
reset_queue
printf 'always-fails\n' >"$test_dir/logs/notify-queue/ccc.msg"
TEST_CURL_CODE=500 run_notify --flush
[ -f "$test_dir/logs/notify-queue/ccc.msg" ]
[ "$(cat "$test_dir/logs/notify-queue/ccc.msg.retry")" = 1 ]
TEST_CURL_CODE=500 run_notify --flush
[ ! -e "$test_dir/logs/notify-queue/ccc.msg" ]
[ -f "$test_dir/logs/notify-queue/dead/ccc.msg" ]
echo 'PASS: queue retries are bounded and end in a dead letter'

write_conf http://hook.example 10 5 5
reset_queue
printf 'single-message\n' >"$test_dir/logs/notify-queue/ddd.msg"
TEST_CURL_SLEEP=1 run_notify --flush >"$test_dir/flush1.out" 2>&1 &
first=$!
sleep 0.1
TEST_CURL_SLEEP=1 run_notify --flush >"$test_dir/flush2.out" 2>&1 &
second=$!
wait "$first"
wait "$second"
[ "$(wc -l <"$test_dir/curl.log")" -eq 1 ]
[ ! -e "$test_dir/logs/notify-queue/ddd.msg" ]
echo 'PASS: concurrent flushes are serialized and deliver a queue item once'

write_conf http://hook.example 2 5 5
reset_queue
TEST_CURL_CODE=500 run_notify WARN cap 'cap-message-1'
TEST_CURL_CODE=500 run_notify WARN cap 'cap-message-2'
TEST_CURL_CODE=500 run_notify WARN cap 'cap-message-3'
[ "$(find "$test_dir/logs/notify-queue" -name '*.msg' | wc -l)" -eq 2 ]
echo 'PASS: queue size remains bounded'
