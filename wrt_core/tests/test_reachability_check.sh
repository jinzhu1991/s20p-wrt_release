#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
SRC="$ROOT/wrt_core/files/S20P-WIFI-YES/usr/bin/reachability-check"
test_dir=$(mktemp -d)
trap 'rm -rf -- "$test_dir"' EXIT
mkdir -p "$test_dir/bin" "$test_dir/uci"

cat >"$test_dir/bin/uci" <<'EOF'
#!/bin/sh
while [ "${1:-}" = "-q" ]; do shift; done
cmd=${1:-}; shift || :
case "$cmd" in
	get)
		case "$1" in
			reachability.config.interval) cat "$TEST_UCI_STATE/interval" ;;
			reachability.*)
				key=${1#reachability.}
				cat "$TEST_UCI_STATE/$key"
				;;
			*) exit 1 ;;
		esac
		;;
	show)
		[ "$1" = reachability ] || exit 1
		cat "$TEST_UCI_STATE/show"
		;;
	*) exit 1 ;;
esac
EOF
cat >"$test_dir/bin/curl" <<'EOF'
#!/bin/sh
url=
for arg in "$@"; do url=$arg; done
printf '%s\n' "$url" >>"$TEST_CURL_LOG"
if [ "${TEST_CHANGE_CONFIG:-0}" = 1 ] && [ ! -f "$TEST_UCI_STATE/changed" ]; then
	: >"$TEST_UCI_STATE/changed"
	printf '60\n' >"$TEST_UCI_STATE/interval"
	printf 'reachability.site2=site\n' >"$TEST_UCI_STATE/show"
	printf 'New\n' >"$TEST_UCI_STATE/site2.name"
	printf 'N\n' >"$TEST_UCI_STATE/site2.short"
	printf 'http://new.example\n' >"$TEST_UCI_STATE/site2.url"
fi
[ -z "${TEST_CURL_SLEEP:-}" ] || sleep "$TEST_CURL_SLEEP"
printf '%s 0.010\n' "${TEST_CURL_CODE:-200}"
EOF
chmod +x "$test_dir/bin/"*

sed \
	-e "s|/etc/config/reachability|$test_dir/reachability.conf|g" \
	-e "s|/tmp/reachability-generation\.|$test_dir/reachability-generation.|g" \
	-e "s|/tmp/reachability\.lock|$test_dir/reachability.lock|g" \
	-e "s|/tmp/reachability\.json|$test_dir/reachability.json|g" \
	-e "s|/tmp/reachability\.|$test_dir/reachability.|g" \
	"$SRC" >"$test_dir/check.sh"

reset_config() {
	rm -rf "$test_dir/uci/"* "$test_dir/reachability.json" "$test_dir/reachability.lock" "$test_dir/curl.log" "$test_dir/changed"
	: >"$test_dir/reachability.conf"
	printf '300\n' >"$test_dir/uci/interval"
	printf 'reachability.site1=site\nreachability.site2=site\n' >"$test_dir/uci/show"
	printf 'Old\n' >"$test_dir/uci/site1.name"
	printf 'O\n' >"$test_dir/uci/site1.short"
	printf 'http://old.example\n' >"$test_dir/uci/site1.url"
	printf 'Second\n' >"$test_dir/uci/site2.name"
	printf 'S\n' >"$test_dir/uci/site2.short"
	printf 'http://second.example\n' >"$test_dir/uci/site2.url"
}
run_check() {
	PATH="$test_dir/bin:$PATH" TEST_UCI_STATE="$test_dir/uci" \
		TEST_CURL_LOG="$test_dir/curl.log" TEST_CURL_CODE="${TEST_CURL_CODE:-200}" \
		TEST_CURL_SLEEP="${TEST_CURL_SLEEP:-}" TEST_CHANGE_CONFIG="${TEST_CHANGE_CONFIG:-0}" \
		sh "$test_dir/check.sh" "$@"
}

reset_config
old_generation=$(run_check --generation)
printf '60\n' >"$test_dir/uci/interval"
new_generation=$(run_check --generation)
[ "$old_generation" != "$new_generation" ]
echo 'PASS: cache generation changes with effective configuration'

reset_config
mkdir "$test_dir/reachability.lock"
touch -d '2 minutes ago' "$test_dir/reachability.lock"
run_check
[ -f "$test_dir/reachability.json" ]
[ -f "$test_dir/reachability.lock" ]
[ ! -d "$test_dir/reachability.lock" ]
echo 'PASS: stale legacy lock directory is recovered'

reset_config
mkdir "$test_dir/reachability.lock"
run_check
[ ! -e "$test_dir/reachability.json" ]
[ ! -e "$test_dir/curl.log" ]
echo 'PASS: fresh legacy lock still prevents overlapping probes'

reset_config
TEST_CURL_SLEEP=1 run_check >"$test_dir/first.out" 2>&1 &
first=$!
sleep 0.1
TEST_CURL_SLEEP=1 run_check >"$test_dir/second.out" 2>&1 &
second=$!
wait "$first"
wait "$second"
[ "$(wc -l <"$test_dir/curl.log")" -eq 2 ]
echo 'PASS: flock serializes probes and prevents duplicate concurrent checks'

reset_config
TEST_CHANGE_CONFIG=1 run_check
final_generation=$(run_check --generation)
python3 - "$test_dir/reachability.json" "$final_generation" <<'PY'
import json
import sys
with open(sys.argv[1], encoding="utf-8") as handle:
    data = json.load(handle)
assert data["generation"] == sys.argv[2], data
assert [site["id"] for site in data["sites"]] == ["site2"], data
assert data["sites"][0]["name"] == "New", data
PY
[ "$(grep -c '^http://old.example$' "$test_dir/curl.log")" -eq 1 ]
[ "$(grep -c '^http://new.example$' "$test_dir/curl.log")" -eq 1 ]
echo 'PASS: a check reruns after its configuration generation changes'
