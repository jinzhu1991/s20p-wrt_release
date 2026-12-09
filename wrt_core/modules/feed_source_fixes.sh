#!/usr/bin/env bash
# install_feeds 前的 feed 工作树修正。

remove_unwanted_packages() {
    # 移除将由 custom_feed 接管或会产生冲突的上游包。
    local luci_packages=(
        "luci-app-passwall" "luci-app-ddns-go" "luci-app-rclone" "luci-app-ssr-plus"
        "luci-app-vssr" "luci-app-daed" "luci-app-dae" "luci-app-alist" "luci-app-homeproxy"
        "luci-app-haproxy-tcp" "luci-app-openclash" "luci-app-mihomo" "luci-app-appfilter"
        "luci-app-msd_lite" "luci-app-unblockneteasemusic" "luci-app-adguardhome"
    )
    local packages_net=(
        "haproxy" "xray-core" "xray-plugin" "dns2socks" "alist" "hysteria"
        "mosdns" "adguardhome" "ddns-go" "naiveproxy" "shadowsocks-rust"
        "sing-box" "v2ray-core" "v2ray-geodata" "v2ray-plugin" "tuic-client"
        "chinadns-ng" "ipt2socks" "tcping" "trojan-plus" "simple-obfs" "shadowsocksr-libev"
        "dae" "daed" "mihomo" "geoview" "open-app-filter" "msd_lite"
    )
    local packages_utils=(
        "cups"
    )
    if supports_ucode_luci_themes; then
        luci_packages+=(
            "luci-app-argon-config" "luci-theme-argon"
            "luci-app-aurora-config" "luci-theme-aurora"
        )
    fi
    if [[ ${DAED_PACKAGES_ENABLED:-0} == "1" ]]; then
        luci_packages+=("luci-app-daede")
    fi
    if [[ ${HONK_PACKAGES_ENABLED:-0} == "1" ]]; then
        luci_packages+=("luci-app-honk")
        packages_net+=("honk")
    fi
    for pkg in "${luci_packages[@]}"; do
        if [[ -d ./feeds/luci/applications/$pkg ]]; then
            \rm -rf ./feeds/luci/applications/$pkg
        fi
        if [[ -d ./feeds/luci/themes/$pkg ]]; then
            \rm -rf ./feeds/luci/themes/$pkg
        fi
    done

    for pkg in "${packages_net[@]}"; do
        if [[ -d ./feeds/packages/net/$pkg ]]; then
            \rm -rf ./feeds/packages/net/$pkg
        fi
    done

    for pkg in "${packages_utils[@]}"; do
        if [[ -d ./feeds/packages/utils/$pkg ]]; then
            \rm -rf ./feeds/packages/utils/$pkg
        fi
    done

    if [[ -d ./package/istore ]]; then
        \rm -rf ./package/istore
    fi

    if [ -d "$BUILD_DIR/target/linux/qualcommax/base-files/etc/uci-defaults" ]; then
        find "$BUILD_DIR/target/linux/qualcommax/base-files/etc/uci-defaults/" -type f -name "99*.sh" -exec rm -f {} +
    fi
}


update_homeproxy() {
    local repo_url="https://github.com/immortalwrt/homeproxy.git"
    local target_dir="$(get_custom_feed_worktree_dir)/luci-app-homeproxy"

    if [ -d "$target_dir" ]; then
        echo "正在更新 homeproxy..."
        rm -rf "$target_dir"
        if ! git_retry clone --depth 1 "$repo_url" "$target_dir"; then
            echo "错误：从 $repo_url 克隆 homeproxy 仓库失败" >&2
            exit 1
        fi
        if ! pin_repo_to_commit "$target_dir" "immortalwrt/homeproxy"; then
            echo "错误：无法固定 homeproxy 源码提交" >&2
            exit 1
        fi
    fi
}


# Lucky release directories are immutable inputs, not a "latest" feed.
# Keep these values in sync with the official checksums.txt when upgrading.
LUCKY_VERSION="3.10.0"
LUCKY_RELEASE_DIR="v3.10.0beta"
LUCKY_RELEASE_NAME="3.10.0_wanji_docker"
LUCKY_DOWNLOAD_BASE_URL="https://release.66666.host/$LUCKY_RELEASE_DIR/$LUCKY_RELEASE_NAME"
declare -A LUCKY_SHA256=(
    [arm64]="2b44be62fcb484c03976dc4eb62b9feabeedd01d631210b9d2ee1807262c5a63"
    [armv7]="e79001cc3b9e233b6ef67ee490df2d9abee1cae674f5ba9584c97b2f326dd041"
    [i386]="08545c7c8291370963b4fe2b8b0c6816f12af9d3a1898c9aab61bc958864bd9f"
    [x86_64]="00152b414af6b08ac0088e9354175bad31a848c0bc34244dd1e567a8e2ed47ca"
)


fetch_verified_raw_file() {
    local url="$1"
    local expected_sha256="$2"
    local output_file="$3"
    local tmp_file actual_sha256

    tmp_file=$(mktemp) || return 1
    if ! curl_retry -fsSL -o "$tmp_file" "$url"; then
        echo "错误：从 $url 下载文件失败" >&2
        rm -f "$tmp_file"
        return 1
    fi

    actual_sha256=$(sha256sum "$tmp_file" | awk '{print $1}')
    if [ "$actual_sha256" != "$expected_sha256" ]; then
        echo "错误：$url 的 SHA256 不匹配（预期 $expected_sha256，实际 $actual_sha256）" >&2
        rm -f "$tmp_file"
        return 1
    fi

    chmod 0644 "$tmp_file"
    mv "$tmp_file" "$output_file"
}


update_lucky() {
    local lucky_repo_url="https://github.com/gdy666/luci-app-lucky.git"
    local target_custom_feed_dir="$(get_custom_feed_worktree_dir)"
    local lucky_dir="$target_custom_feed_dir/lucky"
    local luci_app_lucky_dir="$target_custom_feed_dir/luci-app-lucky"

    if [ ! -d "$lucky_dir" ] || [ ! -d "$luci_app_lucky_dir" ]; then
        echo "Warning: $lucky_dir 或 $luci_app_lucky_dir 不存在，跳过 lucky 源代码更新。" >&2
    else
        local tmp_dir
        tmp_dir=$(mktemp -d)

        echo "正在从 $lucky_repo_url 稀疏检出 luci-app-lucky 和 lucky..."

        if ! git_retry clone --depth 1 --filter=blob:none --no-checkout "$lucky_repo_url" "$tmp_dir"; then
            echo "错误：从 $lucky_repo_url 克隆仓库失败" >&2
            rm -rf "$tmp_dir"
            return 1
        fi
        if ! pin_repo_to_commit "$tmp_dir" "gdy666/luci-app-lucky"; then
            echo "错误：无法固定 luci-app-lucky 源码提交" >&2
            rm -rf "$tmp_dir"
            return 1
        fi

        pushd "$tmp_dir" >/dev/null
        git_retry sparse-checkout init --cone
        git_retry sparse-checkout set luci-app-lucky lucky || {
            echo "错误：稀疏检出 luci-app-lucky 或 lucky 失败" >&2
            popd >/dev/null
            rm -rf "$tmp_dir"
            return 1
        }
        git_retry checkout --quiet || {
            popd >/dev/null
            rm -rf "$tmp_dir"
            return 1
        }

        \cp -rf "$tmp_dir/luci-app-lucky/." "$luci_app_lucky_dir/"
        \cp -rf "$tmp_dir/lucky/." "$lucky_dir/"

        popd >/dev/null
        rm -rf "$tmp_dir"
        echo "luci-app-lucky 和 lucky 源代码更新完成。"
    fi

    local lucky_conf="$(get_custom_feed_worktree_dir)/lucky/files/luckyuci"
    if [ -f "$lucky_conf" ]; then
        sed -i "s/option enabled '1'/option enabled '0'/g" "$lucky_conf"
        sed -i "s/option logger '1'/option logger '0'/g" "$lucky_conf"
    fi

    local makefile_path="$(get_custom_feed_worktree_dir)/lucky/Makefile"
    if [ ! -f "$makefile_path" ]; then
        echo "Warning: lucky Makefile not found. Skipping." >&2
        return 0
    fi

    local hash_args=()
    local arch
    for arch in arm64 armv7 i386 x86_64; do
        hash_args+=("$arch=${LUCKY_SHA256[$arch]}")
    done

    echo "正在更新 lucky Makefile: $LUCKY_RELEASE_DIR/$LUCKY_RELEASE_NAME..."
    if ! python3 - "$makefile_path" "$LUCKY_VERSION" "$LUCKY_DOWNLOAD_BASE_URL" "${hash_args[@]}" <<'PY'
import pathlib
import sys

makefile = pathlib.Path(sys.argv[1])
version = sys.argv[2]
download_base_url = sys.argv[3].rstrip("/")
hashes = dict(item.split("=", 1) for item in sys.argv[4:])
if set(hashes) != {"arm64", "armv7", "i386", "x86_64"}:
    raise SystemExit("Lucky SHA256 架构集合不完整")
if any(len(value) != 64 or any(char not in "0123456789abcdef" for char in value) for value in hashes.values()):
    raise SystemExit("Lucky SHA256 格式无效")

lines = makefile.read_text(encoding="utf-8").splitlines(keepends=True)
begin_marker = "# BEGIN S20P Lucky SHA256\n"
end_marker = "# END S20P Lucky SHA256\n"
cleaned = []
in_managed_block = False
for line in lines:
    if line == begin_marker:
        if in_managed_block:
            raise SystemExit("Lucky SHA256 管理块重复")
        in_managed_block = True
        continue
    if line == end_marker:
        if not in_managed_block:
            raise SystemExit("Lucky SHA256 管理块结束标记孤立")
        in_managed_block = False
        continue
    if not in_managed_block:
        cleaned.append(line)
if in_managed_block:
    raise SystemExit("Lucky SHA256 管理块未闭合")
lines = cleaned

assignments = {
    "PKG_VERSION": version,
    "PKG_SOURCE": "$(PKG_NAME)_$(PKG_VERSION)_Linux_$(LUCKY_ARCH)_wanji_docker.tar.gz",
    "PKG_SOURCE_URL": download_base_url,
}
for name, value in assignments.items():
    indexes = [
        index for index, line in enumerate(lines)
        if line.startswith(f"{name}:=")
    ]
    if len(indexes) != 1:
        raise SystemExit(f"Lucky Makefile 中未找到唯一的 {name}")
    lines[indexes[0]] = f"{name}:={value}\n"

hash_indexes = [
    index for index, line in enumerate(lines)
    if line.startswith("PKG_HASH:=")
]
if len(hash_indexes) > 1:
    raise SystemExit("Lucky Makefile 中包含多个 PKG_HASH 定义")
if hash_indexes:
    insert_at = hash_indexes[0]
    del lines[insert_at]
else:
    source_url_indexes = [
        index for index, line in enumerate(lines)
        if line.startswith("PKG_SOURCE_URL:=")
    ]
    if len(source_url_indexes) != 1:
        raise SystemExit("Lucky Makefile 中未找到唯一的 PKG_SOURCE_URL")
    insert_at = source_url_indexes[0] + 1

block = [begin_marker]
block.extend(f"LUCKY_SHA256_{arch}:={hashes[arch]}\n" for arch in ("arm64", "armv7", "i386", "x86_64"))
block.extend([
    "ifeq ($(filter $(LUCKY_ARCH),arm64 armv7 i386 x86_64),)\n",
    "$(warning Unsupported Lucky architecture '$(LUCKY_ARCH)' for pinned wanji_docker release)\n",
    "endif\n",
    "PKG_HASH:=$(or $(LUCKY_SHA256_$(LUCKY_ARCH)),invalid)\n",
    end_marker,
])
lines[insert_at:insert_at] = block

makefile.write_text("".join(lines), encoding="utf-8")
PY
    then
        echo "错误：lucky Makefile 更新失败，停止构建以避免未固定下载。" >&2
        return 1
    fi

    echo "lucky Makefile 已固定到 wanji_docker 版 Lucky $LUCKY_VERSION：$LUCKY_DOWNLOAD_BASE_URL"
}


remove_attendedsysupgrade() {
    find "$BUILD_DIR/feeds/luci/collections" -name "Makefile" | while read -r makefile; do
        if grep -q "luci-app-attendedsysupgrade" "$makefile"; then
            sed -i "/luci-app-attendedsysupgrade/d" "$makefile"
            echo "Removed luci-app-attendedsysupgrade from $makefile"
        fi
    done
}


fix_mkpkg_format_invalid() {
    local custom_feed_worktree_dir
    custom_feed_worktree_dir=$(get_custom_feed_worktree_dir)

    if [[ $BUILD_DIR =~ "imm-nss" ]]; then
        if [ -f "$custom_feed_worktree_dir/v2ray-geodata/Makefile" ]; then
            sed -i 's/VER)-\$(PKG_RELEASE)/VER)-r\$(PKG_RELEASE)/g' "$custom_feed_worktree_dir/v2ray-geodata/Makefile"
        fi
        if [ -f "$custom_feed_worktree_dir/luci-lib-taskd/Makefile" ]; then
            sed -i 's/>=1\.0\.3-1/>=1\.0\.3-r1/g' "$custom_feed_worktree_dir/luci-lib-taskd/Makefile"
        fi
        if [ -f "$custom_feed_worktree_dir/luci-app-openclash/Makefile" ]; then
            sed -i 's/PKG_RELEASE:=beta/PKG_RELEASE:=1/g' "$custom_feed_worktree_dir/luci-app-openclash/Makefile"
        fi
        if [ -f "$custom_feed_worktree_dir/luci-app-quickstart/Makefile" ]; then
            sed -i 's/PKG_VERSION:=0\.8\.16-1/PKG_VERSION:=0\.8\.16/g' "$custom_feed_worktree_dir/luci-app-quickstart/Makefile"
            sed -i 's/PKG_RELEASE:=$/PKG_RELEASE:=1/g' "$custom_feed_worktree_dir/luci-app-quickstart/Makefile"
        fi
        if [ -f "$custom_feed_worktree_dir/luci-app-store/Makefile" ]; then
            sed -i 's/PKG_VERSION:=0\.1\.27-1/PKG_VERSION:=0\.1\.27/g' "$custom_feed_worktree_dir/luci-app-store/Makefile"
            sed -i 's/PKG_RELEASE:=$/PKG_RELEASE:=1/g' "$custom_feed_worktree_dir/luci-app-store/Makefile"
        fi
    fi
}


update_tcping() {
    local tcping_path="$(get_custom_feed_worktree_dir)/tcping/Makefile"
    local url="https://raw.githubusercontent.com/Openwrt-Passwall/openwrt-passwall-packages/009e8168cbbe1262f6cb65a385a28c9b1d82ae66/tcping/Makefile"
    local sha256="75be118f0f9867a323a69037095dc7f323e601b88877fc16307499322e5477ad"

    if [ -d "$(dirname "$tcping_path")" ]; then
        echo "正在更新 tcping Makefile..."
        if ! fetch_verified_raw_file "$url" "$sha256" "$tcping_path"; then
            echo "错误：无法获取已固定的 tcping Makefile" >&2
            exit 1
        fi
    fi
}


apply_passwall_tweaks() {
    local chnlist_path="$(get_custom_feed_worktree_dir)/luci-app-passwall/root/usr/share/passwall/rules/chnlist"
    if [ -f "$chnlist_path" ]; then
        >"$chnlist_path"
    fi

    local xray_util_path="$(get_custom_feed_worktree_dir)/luci-app-passwall/luasrc/passwall/util_xray.lua"
    if [ -f "$xray_util_path" ]; then
        sed -i 's/maxRTT = "1s"/maxRTT = "2s"/g' "$xray_util_path"
        sed -i 's/sampling = 3/sampling = 5/g' "$xray_util_path"
    fi
}


update_mosdns_deconfig() {
    local mosdns_conf="$(get_custom_feed_worktree_dir)/luci-app-mosdns/root/etc/config/mosdns"
    if [ -d "${mosdns_conf%/*}" ] && [ -f "$mosdns_conf" ]; then
        sed -i 's/8000/300/g' "$mosdns_conf"
        sed -i 's/5335/5336/g' "$mosdns_conf"
    fi
}


fix_quickstart() {
    local file_path="$(get_custom_feed_worktree_dir)/luci-app-quickstart/luasrc/controller/istore_backend.lua"
    local makefile_path="$(get_custom_feed_worktree_dir)/quickstart/Makefile"
    local url="https://gist.githubusercontent.com/puteulanus/1c180fae6bccd25e57eb6d30b7aa28aa/raw/5582185bf6654f1ee858729e0c4746cdc926cf1d/istore_backend.lua"
    local sha256="5eb5e0524a42b62895ee8163d50bf1d78999db7c1321646fdcca3c99c26249e2"
    if [ -f "$file_path" ]; then
        echo "正在修复 quickstart..."
        if ! fetch_verified_raw_file "$url" "$sha256" "$file_path"; then
            echo "错误：无法获取已固定的 istore_backend.lua" >&2
            exit 1
        fi
    fi

    if [ -f "$makefile_path" ]; then
        echo "正在移除 quickstart 非必要存储依赖..."
        sed -i \
            -e '/^[[:space:]]*DEPENDS:=/,/^[[:space:]]*URL:=/ s/[[:space:]]*+smartmontools-drivedb//g' \
            -e '/^[[:space:]]*DEPENDS:=/,/^[[:space:]]*URL:=/ s/[[:space:]]*+smartmontools//g' \
            -e '/^[[:space:]]*DEPENDS:=/,/^[[:space:]]*URL:=/ s/[[:space:]]*+mdadm//g' \
            -e '/^[[:space:]]*DEPENDS:=/,/^[[:space:]]*URL:=/ s/[[:space:]]*+parted//g' \
            -e '/^[[:space:]]*DEPENDS:=/,/^[[:space:]]*URL:=/ s/[[:space:]]*+e2fsprogs//g' \
            "$makefile_path"
    fi
}


update_oaf_deconfig() {
    local init_path="$(get_custom_feed_worktree_dir)/open-app-filter/files/appfilter.init"
    local conf_path="$(get_custom_feed_worktree_dir)/open-app-filter/files/appfilter.config"
    local uci_def="$(get_custom_feed_worktree_dir)/luci-app-oaf/root/etc/uci-defaults/94_feature_3.0"
    local disable_path="$(get_custom_feed_worktree_dir)/luci-app-oaf/root/etc/uci-defaults/99_disable_oaf"

    if [ -f "$init_path" ] && grep -q '^[[:space:]]*ensure_default_configs$' "$init_path"; then
        sed -i \
            -e '/config appfilter appfilter/,/config macfilter macfilter/ s/option enable 1/option enable 0/' \
            -e '/config macfilter macfilter/,/config record / s/option enable 1/option enable 0/' \
            -e "/config record 'record'/,/config network network/ s/option enable '1'/option enable '0'/" \
            "$init_path"

        if ! grep -Fq 'uci -q get fwx.appfilter.enable' "$init_path"; then
            sed -i '/^[[:space:]]*ensure_default_configs$/a\
\tif [ "$(uci -q get fwx.appfilter.enable)" != "1" ] && [ "$(uci -q get fwx.macfilter.enable)" != "1" ] && [ "$(uci -q get fwx.record.enable)" != "1" ]; then\
\t\treturn 0\
\tfi' "$init_path"
        fi
    fi

    if [ -d "${conf_path%/*}" ] && [ -f "$conf_path" ]; then
        sed -i \
            -e "s/record_enable '1'/record_enable '0'/g" \
            -e "s/disable_hnat '1'/disable_hnat '0'/g" \
            -e "s/auto_load_engine '1'/auto_load_engine '0'/g" \
            "$conf_path"
    fi

    if [ -d "${uci_def%/*}" ] && [ -f "$uci_def" ]; then
        sed -i '/\(disable_hnat\|auto_load_engine\)/d' "$uci_def"

        cat >"$disable_path" <<-EOF
#!/bin/sh
[ "\$(uci get appfilter.global.enable 2>/dev/null)" = "0" ] && {
    /etc/init.d/appfilter disable
    /etc/init.d/appfilter stop
}
EOF
        chmod +x "$disable_path"
    fi
}


fix_easytier_mk() {
    local mk_path="$(get_custom_feed_worktree_dir)/luci-app-easytier/easytier/Makefile"
    if [ -f "$mk_path" ]; then
        sed -i 's/!@(mips||mipsel)/!TARGET_mips \&\& !TARGET_mipsel/g' "$mk_path"
    fi
}


remove_tweaked_packages() {
    local target_mk="$BUILD_DIR/include/target.mk"
    if [ -f "$target_mk" ]; then
        if grep -q "^DEFAULT_PACKAGES += \$(DEFAULT_PACKAGES.tweak)" "$target_mk"; then
            sed -i 's/DEFAULT_PACKAGES += $(DEFAULT_PACKAGES.tweak)/# DEFAULT_PACKAGES += $(DEFAULT_PACKAGES.tweak)/g' "$target_mk"
        fi
    fi
}
