#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
test_dir=$(mktemp -d)
trap 'rm -rf -- "$test_dir"' EXIT
mkdir -p "$test_dir/bin" "$test_dir/src" "$test_dir/target" "$test_dir/uci"
printf 'geoip\n' >"$test_dir/src/GeoIP.dat"
printf 'geosite\n' >"$test_dir/src/GeoSite.dat"
mkdir -p "$test_dir/src/rule_provider"
printf 'rule\n' >"$test_dir/src/rule_provider/a.yaml"

cat >"$test_dir/bin/uci" <<EOF
#!/bin/sh
cfg="$test_dir/uci/config"
case "\$1 \$2 \$3" in
	'-q get openclash_data.main.path') [ -s "\$cfg" ] && cat "\$cfg" ;;
	'-q set '*) printf '%s\n' "\$3" | sed 's/^openclash_data.main.path=//' >"\$cfg" ;;
	'-q commit '*) ;;
	*) exit 1 ;;
esac
EOF
cat >"$test_dir/bin/mountpoint" <<'EOF'
#!/bin/sh
[ "$1" = "-q" ] && shift
[ "$1" = "$TEST_TARGET" ]
EOF
cat >"$test_dir/bin/logger" <<'EOF'
#!/bin/sh
exit 0
EOF
chmod +x "$test_dir/bin/"*

export PATH="$test_dir/bin:$PATH"
export TEST_TARGET="$test_dir/target"
export OPENCLASH_DATA_SRC="$test_dir/src"
SCRIPT="$test_dir/openclash-data"
cp "$ROOT/wrt_core/files/S20P-WIFI-YES/usr/bin/openclash-data" "$SCRIPT"

sh "$SCRIPT" set "$test_dir/target" >/dev/null
[ -L "$test_dir/src/GeoIP.dat" ]
[ "$(readlink "$test_dir/src/GeoIP.dat")" = "$test_dir/target/GeoIP.dat" ]
grep -qx geoip "$test_dir/target/GeoIP.dat"
[ -L "$test_dir/src/rule_provider" ]
[ -f "$test_dir/target/rule_provider/a.yaml" ]
echo 'PASS: data files move to the configured directory and become symlinks'

sh "$SCRIPT" set "$test_dir/target" >/dev/null
[ "$(grep -c . "$test_dir/target/GeoIP.dat")" -eq 1 ]
echo 'PASS: repeated set is idempotent'

if sh "$SCRIPT" set /tmp >"$test_dir/error.log" 2>&1; then
	echo 'FAIL: non-mountpoint path was accepted' >&2
	exit 1
fi
grep -q 'not a mountpoint' "$test_dir/error.log"
echo 'PASS: non-mountpoint path is rejected'

sh "$SCRIPT" revert >/dev/null
[ ! -L "$test_dir/src/GeoIP.dat" ]
grep -qx geoip "$test_dir/src/GeoIP.dat"
echo 'PASS: revert moves data back to /etc/openclash'
