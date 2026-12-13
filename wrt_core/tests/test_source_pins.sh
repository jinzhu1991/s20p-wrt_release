#!/usr/bin/env bash
set -euo pipefail

BASE_PATH=$(cd "$(dirname "$0")/.." && pwd)
lock="$BASE_PATH/custom_feed.lock"
test_dir=$(mktemp -d)
trap 'rm -rf -- "$test_dir"' EXIT

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

# Every data record must be a full immutable revision, never a branch name.
while IFS='|' read -r label revision repo branch; do
    case "$label" in
        ''|'#'*) continue ;;
    esac
    [[ $revision =~ ^[0-9a-f]{40}$ ]] || fail "$label has a non-full revision: $revision"
    [[ -n $repo && -n $branch ]] || fail "$label has an incomplete git pin"
done < "$lock"

# Raw-file records carry a SHA256 and a URL containing the same revision.
while IFS='|' read -r label revision sha256 url; do
    case "$label" in
        tcping/Makefile|quickstart/istore_backend.lua|ath11k-firmware/Makefile) ;;
        *) continue ;;
    esac
    [[ $revision =~ ^[0-9a-f]{40}$ ]] || fail "$label has a non-full revision"
    [[ $sha256 =~ ^[0-9a-f]{64}$ ]] || fail "$label has an invalid SHA256"
    [[ $url == *"/$revision/"* ]] || fail "$label URL does not contain its revision"
done < "$lock"
echo "PASS: custom_feed.lock contains only full commit/revision pins"

required_labels=(
    gdy666/luci-app-lucky
    immortalwrt/homeproxy
    ZqinKing/openwrt-smartdns
    pymumu/luci-app-smartdns
    lisaac/luci-app-dockerman
    lisaac/luci-lib-docker
    sbwml/packages_lang_golang
    immortalwrt/immortalwrt
    NONGFAH/luci-app-athena-led
    sirpdboy/luci-app-timecontrol
    dl12345/mwan3
    dl12345/luci-app-mwan3
    sbwml/luci-app-quickfile
    sbwml/luci-theme-argon
    eamonxg/luci-theme-aurora
    eamonxg/luci-app-aurora-config
    adminchenyu/eMMC-Health
)
for label in "${required_labels[@]}"; do
    awk -F'|' -v label="$label" '$1 == label && $2 ~ /^[0-9a-f]{40}$/ {found=1} END {exit !found}' "$lock" \
        || fail "missing pin for $label"
done
echo "PASS: all active auxiliary source labels have lockfile pins"

feed_module="$BASE_PATH/modules/feed_source_fixes.sh"
package_module="$BASE_PATH/modules/package_source_updates.sh"
target_module="$BASE_PATH/modules/target_fixes.sh"

for label in \
    gdy666/luci-app-lucky immortalwrt/homeproxy \
    ZqinKing/openwrt-smartdns pymumu/luci-app-smartdns \
    lisaac/luci-app-dockerman lisaac/luci-lib-docker \
    sbwml/packages_lang_golang immortalwrt/immortalwrt \
    NONGFAH/luci-app-athena-led sirpdboy/luci-app-timecontrol \
    dl12345/mwan3 dl12345/luci-app-mwan3 sbwml/luci-app-quickfile; do
    grep -Fq "\"$label\"" "$feed_module" "$package_module" || fail "$label is not enforced by a source update"
done
echo "PASS: auxiliary update functions enforce their lockfile labels"

# Mutable raw branch URLs must not remain in the owned modules.
if grep -En 'raw\.githubusercontent\.com/[^" ]+/(refs/heads/)?main/|gistusercontent\.com/[^" ]+/raw/istore_backend\.lua' \
    "$feed_module" "$target_module"; then
    fail "mutable raw main URL remains"
fi
for revision in \
    009e8168cbbe1262f6cb65a385a28c9b1d82ae66 \
    5582185bf6654f1ee858729e0c4746cdc926cf1d \
    f9b0ce7650fdcc7f4793256a3ae43c1132e2bc49; do
    grep -Fq "$revision" "$feed_module" "$target_module" || fail "raw revision $revision is not used"
done
echo "PASS: tcping, QuickStart gist, and ath11k Makefile use immutable revisions"

! grep -q 'api\.github\.com/repos/.*/releases' "$package_module"
source <(sed 's/\r$//' "$package_module")
mkdir -p "$test_dir/package/fixture"
printf 'PKG_NAME:=fixture\nPKG_VERSION:=1.0\n' > "$test_dir/package/fixture/Makefile"
BUILD_DIR="$test_dir"
if update_package fixture > "$test_dir/update-package.out" 2> "$test_dir/update-package.err"; then
    fail "update_package still discovers an upstream version"
fi
grep -q '必须显式指定固定版本' "$test_dir/update-package.err"
echo "PASS: package refresh helper rejects implicit upstream version discovery"

# The recovery step must run before the consumer that requires its output.
update="$BASE_PATH/update.sh"
[[ $(grep -c '^    check_default_settings$' "$update") == 1 ]]
check_line=$(grep -n '^    check_default_settings$' "$update" | cut -d: -f1)
fix_line=$(grep -n '^    fix_default_set$' "$update" | cut -d: -f1)
(( check_line < fix_line )) || fail "check_default_settings still runs after fix_default_set"
echo "PASS: default-settings recovery runs before fix_default_set"

! grep -q 'luci-app-wolultra' "$BASE_PATH/modules/verify.sh" || fail "removed WOL Ultra is still required by feed verification"
echo "PASS: removed WOL Ultra is not required by feed verification"

! grep -Fq '$(error Unsupported Lucky architecture' "$feed_module" || fail "Lucky architecture guard breaks package metadata scanning"
echo "PASS: Lucky architecture guard does not break package metadata scanning"

! grep -q '^CONFIG_PACKAGE_luci-app-wol=n$' "$BASE_PATH/deconfig/compile_base.config" || fail "compile_base overrides required standard WOL"
echo "PASS: compile_base does not disable required standard WOL"

# Sanity-check the lock parser itself against a detached local commit.
source <(sed 's/\r$//' "$BASE_PATH/modules/custom_feed.sh")
mkdir -p "$test_dir/base" "$test_dir/repo"
git -C "$test_dir/repo" init -q
git -C "$test_dir/repo" config user.email test@example.com
git -C "$test_dir/repo" config user.name Test
printf 'one\n' > "$test_dir/repo/file"
git -C "$test_dir/repo" add file
git -C "$test_dir/repo" commit -qm one
sha=$(git -C "$test_dir/repo" rev-parse HEAD)
printf 'fixture|%s|fixture/repo|main\n' "$sha" > "$test_dir/base/custom_feed.lock"
BASE_PATH="$test_dir/base"
pin_repo_to_commit "$test_dir/repo" fixture >/dev/null
[[ $(git -C "$test_dir/repo" rev-parse HEAD) == "$sha" ]]
echo "PASS: auxiliary lock labels use the existing fail-closed commit checkout"
