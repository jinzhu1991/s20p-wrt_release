#!/usr/bin/env bash
set -euo pipefail

BASE_PATH=$(cd "$(dirname "$0")/.." && pwd)
source <(sed 's/\r$//' "$BASE_PATH/modules/target_fixes.sh")

test_dir=$(mktemp -d)
trap 'rm -rf -- "$test_dir"' EXIT
BUILD_DIR="$test_dir/build"
mkdir -p "$BUILD_DIR/include"

version_mk="$BUILD_DIR/include/version.mk"
printf 'VERSION_REPO:=https://downloads.immortalwrt.org/snapshots\n' > "$version_mk"
before=$(sha256sum "$version_mk")
configure_source_apk_repo > "$test_dir/immortal.log"
[[ $before == "$(sha256sum "$version_mk")" ]]
grep -q 'ImmortalWrt 同源' "$test_dir/immortal.log"
echo "PASS: ImmortalWrt APK repositories are not rewritten to OpenWrt"

printf 'VERSION_REPO:=https://downloads.openwrt.org/snapshots\n' > "$version_mk"
before=$(sha256sum "$version_mk")
configure_source_apk_repo > "$test_dir/openwrt.log"
[[ $before == "$(sha256sum "$version_mk")" ]]
grep -q 'base/kmod 升级守卫' "$test_dir/openwrt.log"
echo "PASS: OpenWrt snapshot repositories remain available with an ABI upgrade guard"

printf 'VERSION_REPO:=https://example.invalid/repo\n' > "$version_mk"
if configure_source_apk_repo > "$test_dir/invalid.out" 2> "$test_dir/invalid.err"; then
    echo "FAIL: unrecognized APK repository was accepted" >&2
    exit 1
fi
echo "PASS: unrecognized APK repository configuration fails closed"

install_apk_upgrade_guard
guard="$BUILD_DIR/package/base-files/files/etc/uci-defaults/99-s20p-apk-upgrade-guard"
[[ -x $guard ]]
sh -n "$guard"
echo "PASS: first-boot APK upgrade guard is installed as valid executable shell"

mkdir -p "$test_dir/bin"
cat > "$test_dir/bin/apk" <<'EOF'
#!/bin/sh
set -eu
[ "${1:-}" = "--no-network" ]
[ "${2:-}" = "query" ]
[ "${3:-}" = "--installed" ]
[ "${4:-}" = "--fields" ]
[ "${5:-}" = "name,version" ]
[ "${6:-}" = "base-files" ]
[ "${7:-}" = "kernel" ]
[ "${8:-}" = "kmod-*" ]
cat <<'OUT'
Name: base-files
Version: 1~build123

Name: kernel
Version: 6.18.60~abc-r1

Name: kmod-foo
Version: 6.18.60-r1

Name: kmod-bar
Version: 6.18.60-r1

Name: user-package
Version: 9.9

OUT
EOF
chmod +x "$test_dir/bin/apk"

world="$test_dir/world"
cat > "$world" <<'EOF'
base-files=old
kernel=old
kmod-foo=old
user-package=1
EOF
APK_BIN="$test_dir/bin/apk" APK_WORLD="$world" sh "$guard"
grep -qxF 'base-files=1~build123' "$world"
grep -qxF 'kernel=6.18.60~abc-r1' "$world"
grep -qxF 'kmod-foo=6.18.60-r1' "$world"
grep -qxF 'kmod-bar=6.18.60-r1' "$world"
grep -qxF 'user-package=1' "$world"
! grep -q '^user-package=9.9$' "$world"
echo "PASS: guard pins base/kernel/kmods while preserving unrelated world entries"

first_hash=$(sha256sum "$world")
APK_BIN="$test_dir/bin/apk" APK_WORLD="$world" sh "$guard"
[[ $first_hash == "$(sha256sum "$world")" ]]
echo "PASS: APK upgrade guard is idempotent"

sed -i 's/6\.18\.60/6.18.61/g' "$test_dir/bin/apk"
APK_BIN="$test_dir/bin/apk" APK_WORLD="$world" sh "$guard"
grep -qxF 'kernel=6.18.61~abc-r1' "$world"
grep -qxF 'kmod-foo=6.18.61-r1' "$world"
echo "PASS: a firmware upgrade can advance pins to its newly installed ABI"

cat > "$test_dir/bin/apk-fail" <<'EOF'
#!/bin/sh
exit 42
EOF
chmod +x "$test_dir/bin/apk-fail"
before=$(sha256sum "$world")
if APK_BIN="$test_dir/bin/apk-fail" APK_WORLD="$world" sh "$guard" \
    > "$test_dir/fail.out" 2> "$test_dir/fail.err"; then
    echo "FAIL: guard ignored an APK query failure" >&2
    exit 1
fi
[[ $before == "$(sha256sum "$world")" ]]
echo "PASS: APK query failures leave the existing world constraints untouched"
