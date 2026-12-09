#!/usr/bin/env bash
set -euo pipefail

BASE_PATH=$(cd "$(dirname "$0")/.." && pwd)
source <(sed 's/\r$//' "$BASE_PATH/modules/feed_source_fixes.sh")

test_dir=$(mktemp -d)
trap 'rm -rf -- "$test_dir"' EXIT

get_custom_feed_worktree_dir() {
    printf '%s\n' "$test_dir/feed"
}

curl_retry() {
    printf '%s\n' "$*" >> "$test_dir/unexpected-network-requests"
    return 99
}

[[ $LUCKY_VERSION == 3.10.0 ]]
[[ $LUCKY_RELEASE_DIR == v3.10.0beta ]]
[[ $LUCKY_RELEASE_NAME == 3.10.0_wanji_docker ]]
[[ $LUCKY_DOWNLOAD_BASE_URL == https://release.66666.host/v3.10.0beta/3.10.0_wanji_docker ]]
echo "PASS: Lucky release location is fixed at 3.10.0 wanji_docker"

# The lockfile comment is the human-readable record of the official checksums.
for arch in arm64 armv7 i386 x86_64; do
    locked_hash=$(awk -F'|' -v arch="$arch" '$1 == "# " arch {print $2}' "$BASE_PATH/feeds.lock")
    [[ $locked_hash == "${LUCKY_SHA256[$arch]}" ]]
done
echo "PASS: Lucky hashes match feeds.lock and the official checksums record"

mkdir -p "$test_dir/feed/lucky"
makefile="$test_dir/feed/lucky/Makefile"
cat > "$makefile" <<'EOF'
PKG_NAME:=lucky
PKG_VERSION:=2.27.2
PKG_RELEASE:=1

LUCKY_ARCH:=
ifeq ($(ARCH),aarch64)
  LUCKY_ARCH:=arm64
endif
ifeq ($(ARCH),arm)
  ifeq ($(CONFIG_arm_v7),y)
    LUCKY_ARCH:=armv7
  else ifeq ($(CONFIG_arm_v6),y)
    LUCKY_ARCH:=armv6
  else ifneq ($(filter arm_arm926ej-s arm_xscale,$(ARCH_PACKAGES)),)
    LUCKY_ARCH:=armv5
  endif
endif
ifeq ($(ARCH),i386)
  LUCKY_ARCH:=i386
endif
ifeq ($(ARCH),x86_64)
  LUCKY_ARCH:=x86_64
endif
ifeq ($(ARCH),riscv64)
  LUCKY_ARCH:=riscv64
endif
ifeq ($(ARCH),mips)
  LUCKY_ARCH:=mips_softfloat
endif
ifeq ($(ARCH),mipsel)
  LUCKY_ARCH:=mipsle_softfloat
endif

PKG_SOURCE:=lucky_$(PKG_VERSION)_Linux_$(LUCKY_ARCH).tar.gz
PKG_SOURCE_URL:=https://github.com/gdy666/lucky/releases/download/v$(PKG_VERSION)
PKG_HASH:=skip
PKG_BUILD_DIR:=$(BUILD_DIR)/$(PKG_NAME)-$(PKG_VERSION)

define Build/Prepare
	gzip -dc $(DL_DIR)/$(PKG_SOURCE) | $(HOST_TAR) -C $(PKG_BUILD_DIR) -xf -
	$(Build/Patch)
endef

print-source:
	@printf '%s/%s\n' '$(PKG_SOURCE_URL)' '$(PKG_SOURCE)'
print-hash:
	@printf '%s\n' '$(PKG_HASH)'
print-version:
	@printf '%s\n' '$(PKG_VERSION)'
EOF

awk '/^LUCKY_ARCH:=/{copy=1} /^PKG_SOURCE:=/{exit} copy' "$makefile" > "$test_dir/mapping-before"
sed -n '/^define Build\/Prepare$/,$p' "$makefile" > "$test_dir/prepare-before"

update_lucky > "$test_dir/update.log" 2>&1
[[ ! -e $test_dir/unexpected-network-requests ]]
echo "PASS: Lucky update performs no latest-release discovery or network lookup"

awk '/^LUCKY_ARCH:=/{copy=1} /^PKG_SOURCE:=/{exit} copy' "$makefile" > "$test_dir/mapping-after"
sed -n '/^define Build\/Prepare$/,$p' "$makefile" > "$test_dir/prepare-after"
cmp "$test_dir/mapping-before" "$test_dir/mapping-after"
cmp "$test_dir/prepare-before" "$test_dir/prepare-after"
echo "PASS: existing Lucky architecture mapping and Build/Prepare are preserved"

for arch in arm64 armv7 i386 x86_64; do
    source_url=$(make --no-print-directory -f "$makefile" LUCKY_ARCH="$arch" print-source)
    hash=$(make --no-print-directory -f "$makefile" LUCKY_ARCH="$arch" print-hash)
    [[ $source_url == "$LUCKY_DOWNLOAD_BASE_URL/lucky_3.10.0_Linux_${arch}_wanji_docker.tar.gz" ]]
    [[ $hash == "${LUCKY_SHA256[$arch]}" ]]
    [[ $hash != skip ]]
done
echo "PASS: every published Linux architecture resolves its exact archive and SHA256"

[[ $(make --no-print-directory -f "$makefile" ARCH=aarch64 print-hash) == "${LUCKY_SHA256[arm64]}" ]]
[[ $(make --no-print-directory -f "$makefile" ARCH=x86_64 print-hash) == "${LUCKY_SHA256[x86_64]}" ]]
[[ $(make --no-print-directory -f "$makefile" ARCH=arm CONFIG_arm_v7=y print-hash) == "${LUCKY_SHA256[armv7]}" ]]
echo "PASS: architecture mapping selects the matching verification hash"

unsupported_hash=$(make --no-print-directory -f "$makefile" LUCKY_ARCH=mips_softfloat print-hash 2> "$test_dir/unsupported.err")
[[ $unsupported_hash == invalid ]]
grep -q 'Unsupported Lucky architecture' "$test_dir/unsupported.err"
echo "PASS: architectures without a pinned wanji_docker archive fail closed"

first_hash=$(sha256sum "$makefile")
update_lucky > "$test_dir/update.log" 2>&1
[[ $first_hash == "$(sha256sum "$makefile")" ]]
echo "PASS: repeated Lucky Makefile updates are idempotent"

# Raw-file pins must verify bytes before replacing the destination.
printf 'trusted\n' > "$test_dir/trusted"
trusted_sha=$(sha256sum "$test_dir/trusted" | awk '{print $1}')
curl_retry() {
    local output_file=""
    while (( $# )); do
        case "$1" in
            -o) output_file="$2"; shift ;;
        esac
        shift
    done
    cp "$test_dir/trusted" "$output_file"
}
printf 'old\n' > "$test_dir/raw-output"
fetch_verified_raw_file https://example.invalid/file "$trusted_sha" "$test_dir/raw-output"
cmp "$test_dir/trusted" "$test_dir/raw-output"
printf 'old\n' > "$test_dir/raw-output"
printf 'tampered\n' > "$test_dir/trusted"
if fetch_verified_raw_file https://example.invalid/file "$trusted_sha" "$test_dir/raw-output" \
    > "$test_dir/raw.out" 2> "$test_dir/raw.err"; then
    echo "FAIL: tampered raw content was accepted" >&2
    exit 1
fi
grep -q 'old' "$test_dir/raw-output"
grep -q 'SHA256 不匹配' "$test_dir/raw.err"
echo "PASS: pinned raw files are installed only after SHA256 verification"

# A malformed upstream Makefile must not silently retain PKG_HASH:=skip.
printf 'PKG_NAME:=lucky\nPKG_VERSION:=old\n' > "$makefile"
malformed_before=$(sha256sum "$makefile")
if update_lucky > "$test_dir/malformed.out" 2> "$test_dir/malformed.err"; then
    echo "FAIL: malformed Lucky Makefile was accepted" >&2
    exit 1
fi
[[ $malformed_before == "$(sha256sum "$makefile")" ]]
echo "PASS: Lucky Makefile rewrite failures stop the build without partial edits"

! grep -Eq 'lucky-browse\.json|resolve_latest_lucky_release' "$BASE_PATH/modules/feed_source_fixes.sh"
echo "PASS: floating Lucky discovery code is removed"
