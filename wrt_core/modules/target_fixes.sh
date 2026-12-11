#!/usr/bin/env bash
# target、kernel 与 base system 源码修正。

configure_source_apk_repo() {
    local version_makefile="$BUILD_DIR/include/version.mk"

    if [ ! -f "$version_makefile" ]; then
        echo "错误：当前源码缺少 include/version.mk。" >&2
        return 1
    fi

    # Never rewrite an ImmortalWrt build to consume OpenWrt binaries. The
    # OpenWrt snapshots used by some S20P branches are retained, but the
    # first-boot guard below pins base-files/kernel/kmods to the built ABI.
    if ! python3 - "$version_makefile" <<'PYTHON'
from pathlib import Path
import sys

path = Path(sys.argv[1])
lines = path.read_text().splitlines(keepends=True)
matches = [
    line for line in lines
    if line.startswith("VERSION_REPO:=")
    and (
        "https://downloads.immortalwrt.org" in line
        or "https://downloads.openwrt.org" in line
    )
]
if len(matches) != 1:
    raise SystemExit("include/version.mk 中未找到唯一的 VERSION_REPO 定义")
PYTHON
    then
        return 1
    fi

    if grep -q 'https://downloads\.immortalwrt\.org' "$version_makefile"; then
        echo "保留 ImmortalWrt 同源 APK 软件仓库。"
    else
        echo "保留 OpenWrt APK 软件仓库，并由 base/kmod 升级守卫固定 ABI。"
    fi
}

disable_default_apk_mirror() {
    local settings_path="$BUILD_DIR/package/emortal/default-settings/files/99-default-settings-chinese"

    if [ ! -f "$settings_path" ]; then
        echo "错误：当前源码缺少 99-default-settings-chinese。" >&2
        return 1
    fi

    python3 - "$settings_path" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
text = path.read_text()
start_marker = "if uci -q get system.@imm_init[0].opkg_mirror"
end_marker = 'sed -i.bak "s,https://downloads.immortalwrt.org,$apk_mirror,g" "/etc/apk/repositories.d/distfeeds.list"'

if start_marker not in text and end_marker not in text:
    raise SystemExit(0)
if start_marker not in text or end_marker not in text:
    raise SystemExit("99-default-settings-chinese 中的 APK 镜像替换逻辑不完整")

start = text.index(start_marker)
end = text.index(end_marker, start) + len(end_marker)
while end < len(text) and text[end] in "\r\n":
    end += 1

path.write_text(text[:start].rstrip() + "\n\n" + text[end:].lstrip("\r\n"))
PY

    if grep -qE 'mirrors\.vsean\.net/openwrt|downloads\.immortalwrt\.org,\$apk_mirror' "$settings_path"; then
        echo "错误：ImmortalWrt APK 国内镜像替换逻辑仍然存在。" >&2
        return 1
    fi

    echo "已禁用 APK 国内镜像替换，保留源码对应的官方软件源。"
}

install_apk_upgrade_guard() {
    local guard_path="$BUILD_DIR/package/base-files/files/etc/uci-defaults/99-s20p-apk-upgrade-guard"

    # OpenWrt snapshots roll independently from this ImmortalWrt/S20P build.
    # Exact world constraints prevent apk upgrade from replacing the kernel
    # ABI packages while still allowing unrelated user packages to upgrade.
    install -Dm544 /dev/stdin "$guard_path" <<'EOF'
#!/bin/sh
# Keep base/kmod packages on the ABI shipped by this firmware image.
set -eu

apk_bin=${APK_BIN:-}
[ -n "$apk_bin" ] || apk_bin=$(command -v apk 2>/dev/null || true)
[ -n "$apk_bin" ] || exit 0

apk_world=${APK_WORLD:-/etc/apk/world}
[ -f "$apk_world" ] || : > "$apk_world"

tmp_dir=$(mktemp -d)
trap 'rm -rf "$tmp_dir"' EXIT HUP INT TERM

awk '
    /^[[:space:]]*(base-files|kernel|kmod-[^[:space:]=<>~@!]+)([[:space:]=<>~@!]|$)/ { next }
    { print }
' "$apk_world" > "$tmp_dir/world"

if ! LC_ALL=C "$apk_bin" --no-network query --installed --fields name,version \
    'base-files' 'kernel' 'kmod-*' > "$tmp_dir/installed"; then
    echo "Unable to query installed APK packages; ABI pins were not changed." >&2
    exit 1
fi

awk '
    /^Name:[[:space:]]*/ {
        name = $0
        sub(/^Name:[[:space:]]*/, "", name)
        next
    }
    /^Version:[[:space:]]*/ {
        if (name != "") {
            version = $0
            sub(/^Version:[[:space:]]*/, "", version)
            if (name == "base-files" || name == "kernel" || name ~ /^kmod-/)
                print name "=" version
            name = ""
        }
    }
' "$tmp_dir/installed" | LC_ALL=C sort -u >> "$tmp_dir/world"

if ! cmp -s "$tmp_dir/world" "$apk_world"; then
    cat "$tmp_dir/world" > "$tmp_dir/world.new" && mv -f "$tmp_dir/world.new" "$apk_world"
fi
EOF
}

fix_autocore_mtwifi_temperature() {
    local tempinfo="$BUILD_DIR/package/emortal/autocore/files/tempinfo"
    local patch_file="$BASE_PATH/patches/autocore-tempinfo-mtwifi.patch"

    [ -f "$tempinfo" ] && [ -f "$patch_file" ] || return 0
    grep -q 'get_mtwifi_temp()' "$tempinfo" || return 0
    grep -q 'local mtwifi_present=0' "$tempinfo" && return 0

    if (cd "$BUILD_DIR" && patch -p1 -N -r - -s < "$patch_file"); then
        echo "Applied autocore-tempinfo-mtwifi patch"
    else
        echo "ERROR: autocore-tempinfo-mtwifi.patch failed to apply cleanly" >&2
        return 1
    fi
}

fix_default_set() {
    # 注入默认主题、系统设置和目标平台通用补丁。
    if [ -d "$BUILD_DIR/feeds/luci/collections/" ]; then
        find "$BUILD_DIR/feeds/luci/collections/" -type f -name "Makefile" -exec sed -i "s/luci-theme-bootstrap/luci-theme-$THEME_SET/g" {} \;
    fi

    configure_source_apk_repo
    disable_default_apk_mirror
    install_apk_upgrade_guard

    install -Dm544 "$BASE_PATH/patches/990_set_argon_primary" "$BUILD_DIR/package/base-files/files/etc/uci-defaults/990_set_argon_primary"
    install -Dm544 "$BASE_PATH/patches/991_custom_settings" "$BUILD_DIR/package/base-files/files/etc/uci-defaults/991_custom_settings"
    install -Dm544 "$BASE_PATH/patches/992_set-wifi-uci.sh" "$BUILD_DIR/package/base-files/files/etc/uci-defaults/992_set-wifi-uci.sh"

    if [ -f "$BUILD_DIR/package/emortal/autocore/files/tempinfo" ] && [ -f "$BASE_PATH/patches/autocore-tempinfo-hwmon.patch" ]; then
        if grep -q "hwmon driver name" "$BUILD_DIR/package/emortal/autocore/files/tempinfo"; then
            : # already applied
        elif (cd "$BUILD_DIR" && patch -p1 -N -r - -s < "$BASE_PATH/patches/autocore-tempinfo-hwmon.patch"); then
            echo "Applied autocore-tempinfo-hwmon patch"
        else
            echo "WARNING: autocore-tempinfo-hwmon.patch failed to apply cleanly - rebase needed" >&2
        fi
    fi

    fix_autocore_mtwifi_temperature || return 1

    # rpcd: legacy iStoreOS backends (quickstartd) require values.token in
    # session data. Dropping the patch file into the package's patches/ dir
    # lets the package build apply it to the extracted source.
    if [ -d "$BUILD_DIR/package/system/rpcd" ] && [ -f "$BASE_PATH/patches/rpcd-session-values-token.patch" ]; then
        mkdir -p "$BUILD_DIR/package/system/rpcd/patches"
        \cp -f "$BASE_PATH/patches/rpcd-session-values-token.patch" \
            "$BUILD_DIR/package/system/rpcd/patches/999-session-values-token.patch"
    fi
}

# velocloud_5x0: applied in stage_post_install_package_fixes (after feeds are
# fully installed; running this earlier can silently miss the feed dir).
apply_custom_feed_patches() {
    # istore home-page CPU temperature fallback (coreboot has no
    # thermal_zone0; C2558 coretemp exposes only temp2..temp5). A reject here
    # means the feed file drifted - rebase the patch, don't shadow it.
    local istore_lua="$BUILD_DIR/feeds/custom_feed/luci-app-quickstart/luasrc/controller/istore_backend.lua"
    if [ -f "$istore_lua" ] && [ -f "$BASE_PATH/patches/istore_backend-lua.patch" ]; then
        (cd "$BUILD_DIR/feeds/custom_feed/luci-app-quickstart" && patch -p1 -N -r - -s < "$BASE_PATH/patches/istore_backend-lua.patch") \
            && echo "Applied istore_backend.lua velocloud_5x0 patch" \
            || echo "WARNING: istore_backend-lua.patch failed to apply cleanly - rebase needed" >&2
    fi

    # quickstart moved its authenticated HTTP API to the unix socket
    # /var/run/quickstart/http.sock (init passes --http-unix), but the shipped
    # istore_backend.lua still dials TCP 127.0.0.1:3038. Every
    # /cgi-bin/luci/istore/* request then returns 500 "connect failed" and the
    # home page falls back to placeholders.
    local istore_backend="$BUILD_DIR/feeds/custom_feed/luci-app-quickstart/luasrc/controller/istore_backend.lua"
    if [ -f "$istore_backend" ]; then
        if grep -q 'quickstart/http.sock' "$istore_backend"; then
            echo "istore_backend.lua already uses the quickstart unix socket"
        elif grep -q 'nixio.connect("127.0.0.1", ISTOREOS_PORT)' "$istore_backend"; then
            sed -i 's|local sock = nixio.connect("127.0.0.1", ISTOREOS_PORT)|local sock = nixio.socket("unix", "stream")\n  if sock and not sock:connect("/var/run/quickstart/http.sock") then sock:close(); sock = nil end\n  if not sock then sock = nixio.connect("127.0.0.1", ISTOREOS_PORT) end|' "$istore_backend"
            echo "Patched istore_backend.lua: quickstart unix socket first, TCP 3038 fallback"
        else
            echo "WARNING: istore_backend.lua connect pattern not found - rebase needed" >&2
        fi
    fi

    # The upstream custom_feed ships a stale .rej from an earlier patch; it
    # ends up inside the image. Drop patch leftovers from the feed tree.
    find "$BUILD_DIR/feeds/custom_feed" -name '*.rej' -delete 2>/dev/null

    # ttyd 1.7.7 + libwebsockets 5.1: lws_service() no longer blocks on the
    # libuv loop, so ttyd exits immediately after "Listening on port".
    # Run the loop directly instead (openwrt/packages#31418).
    #
    # NOTE: OpenWrt extracts package sources into build_dir, not into the feed
    # directory, so patching "$ttyd_dir/src/server.c" never worked. Install the
    # patch into the package's patches/ directory instead; OpenWrt applies it
    # during the ttyd prepare step.
    local ttyd_dir="$BUILD_DIR/feeds/packages/utils/ttyd"
    local ttyd_patch_src="$BASE_PATH/patches/ttyd-lws51-uv-run.patch"
    local ttyd_patch_dst="$ttyd_dir/patches/999-ttyd-lws51-uv-run.patch"
    if [ -d "$ttyd_dir" ] && [ -f "$ttyd_patch_src" ]; then
        mkdir -p "$ttyd_dir/patches"
        if [ -f "$ttyd_patch_dst" ] && cmp -s "$ttyd_patch_src" "$ttyd_patch_dst"; then
            echo "ttyd libwebsockets 5.1 patch already installed"
        else
            install -m 644 "$ttyd_patch_src" "$ttyd_patch_dst"
            echo "Installed ttyd libwebsockets 5.1 patch into package patches/"
            rm -rf "$BUILD_DIR"/build_dir/target-*/ttyd-* 2>/dev/null
            rm -f "$BUILD_DIR"/bin/packages/*/packages/ttyd-*.apk 2>/dev/null
            rm -f "$BUILD_DIR"/bin/packages/*/packages/ttyd-*.ipk 2>/dev/null
        fi
    fi

    # S20P: mwan3 3.6.12's `restart` (stop+start) can race: mwan3rtmon starts
    # before table/set inet mwan3 exists and exits with "cannot open nft batch
    # file", leaving the service inactive. Override restart() to reload the
    # idempotent skeleton between stop and start. (A companion S98
    # /etc/init.d/mwan3-pre preloads the skeleton at boot.)
    local mwan3_init="$BUILD_DIR/feeds/packages/net/mwan3/files/etc/init.d/mwan3"
    if [ -f "$mwan3_init" ] && ! grep -q 'S20P: idempotent restart' "$mwan3_init"; then
        cat >> "$mwan3_init" <<'EOF'

# S20P: idempotent restart — reload the nft skeleton after stop so
# mwan3rtmon always finds table/set inet mwan3 before it runs.
restart() {
	stop
	sleep 1
	[ -f /lib/mwan3/mwan3-skeleton.nft ] && nft -f /lib/mwan3/mwan3-skeleton.nft 2>/dev/null
	start
}
EOF
        echo "Applied mwan3 idempotent restart patch"
    fi

    # S20P: tailscale's start_service() runs `tailscaled --cleanup`
    # unconditionally. Calling `start` while the daemon is already running
    # tears down tailscale0 addresses and table 52 routes, while procd does not
    # spawn a second instance: the node keeps answering `tailscale status` and
    # `tailscale ping` (userspace + disco) but TCP replies to peers have no
    # route and time out. Skip the cleanup while the daemon is alive; keep the
    # procd instance declaration below so `start` on a live service stays a
    # no-op instead of dropping the instance.
    local ts_init="$BUILD_DIR/feeds/packages/net/tailscale/files/tailscale.init"
    if [ -f "$ts_init" ] && ! grep -q 'S20P: skip cleanup while running' "$ts_init"; then
        awk '
          /^[[:space:]]*\/usr\/sbin\/tailscaled --cleanup[[:space:]]*$/ && !done {
            match($0, /^[[:space:]]*/)
            ind = substr($0, 1, RLENGTH)
            print ind "# S20P: skip cleanup while running (see BACKLOG B-005)"
            print ind "if ! pidof tailscaled >/dev/null 2>&1; then"
            print ind "  /usr/sbin/tailscaled --cleanup"
            print ind "fi"
            done = 1
            next
          }
          { print }
        ' "$ts_init" > "$ts_init.new" && mv "$ts_init.new" "$ts_init"
        echo "Applied tailscale cleanup-while-running patch"
    fi

    # S20P: tailscaled logs everything (route monitor, disco, control) at
    # err level and floods logread. procd stdout/stderr params cannot
    # discard it (0 inherits procd's syslog pipe, a path string is
    # ignored), so run the daemon via tailscaled-wrap.sh, which sends
    # output to /dev/null unless UCI log_stdout/log_stderr is 1.
    if [ -f "$ts_init" ] && ! grep -q 'tailscaled-wrap' "$ts_init"; then
        if ! python3 - "$ts_init" <<'PYEOF'
import pathlib, sys
p = pathlib.Path(sys.argv[1])
s = p.read_text()
old = 'procd_set_param command /usr/sbin/tailscaled'
new = 'procd_set_param command /usr/bin/tailscaled-wrap.sh'
assert old in s, 'tailscale command line not found'
p.write_text(s.replace(old, new))
PYEOF
        then
            echo "WARNING: tailscale wrapper patch failed to apply - rebase needed" >&2
        else
            echo "Applied tailscale wrapper patch"
        fi
    fi

    # appfilter bundles the LuCI ACL json that luci-app-oaf also ships;
    # apk rejects the duplicate file. The LuCI app is the proper owner.
    local oaf_mk="$BUILD_DIR/feeds/custom_feed/open-app-filter/Makefile"
    if [ -f "$oaf_mk" ] && [ -f "$BASE_PATH/patches/open-app-filter-no-bundled-acl.patch" ]; then
        if (cd "$BUILD_DIR/feeds/custom_feed/open-app-filter" && patch -p1 -N -r - -s < "$BASE_PATH/patches/open-app-filter-no-bundled-acl.patch"); then
            echo "Applied open-app-filter no-bundled-acl patch"
            # force rebuild+repackage: drop build dir and the stale apk
            rm -rf "$BUILD_DIR"/build_dir/target-*/open-app-filter* 2>/dev/null
            rm -f "$BUILD_DIR"/bin/packages/*/custom_feed/appfilter-*.apk 2>/dev/null
        else
            echo "WARNING: open-app-filter-no-bundled-acl.patch failed to apply cleanly - rebase needed" >&2
        fi
    fi

    # Quickstart device card has a "Parental controls" action that offers to
    # install luci-app-oaf. We use the built-in LAN device management instead,
    # so redirect that action to /devicemanagement and never prompt for OAF.
    local qs_js="$BUILD_DIR/feeds/custom_feed/luci-app-quickstart/htdocs/luci-static/quickstart/index.js"
    local qs_app="$BUILD_DIR/feeds/custom_feed/luci-app-quickstart/htdocs/luci-static/quickstart/app.js"
    if [ -f "$qs_app" ] && grep -q 'checkAndInstallApp("luci-app-oaf"' "$qs_app"; then
        python3 - "$qs_app" <<'PY'
import sys
p = sys.argv[1]
s = open(p, encoding='utf-8').read()
old = 'function C(){return B(this,null,function*(){(yield Xt.checkAndInstallApp("luci-app-oaf",c("应用过滤","App filtering")))&&window.location.assign("/cgi-bin/luci/admin/services/appfilter")})}'
new = 'function C(){window.location.assign("/cgi-bin/luci/admin/quickstart/devicemanagement")}'
if old in s:
    s = s.replace(old, new, 1)
    open(p, 'w', encoding='utf-8').write(s)
    print('Patched quickstart parental control -> built-in device management')
else:
    print('WARNING: quickstart OAF action pattern not found')
PY
    fi

    # Port card treats only linkState=="DOWN" as disconnected, so DSA slave
    # ports (LOWERLAYERDOWN without cable) render as connected. UP = connected,
    # everything else = disconnected.
    if [ -f "$qs_js" ] && grep -q 'linkState=="DOWN"' "$qs_js"; then
        sed -i 's|linkState=="DOWN"|linkState!="UP"|g' "$qs_js"
        echo "Patched quickstart index.js linkState disconnected check"
    fi

    # Disk-info entries link to luci-app-diskman, but our builds ship
    # luci-app-mini-diskmanager (both hrefs are the same diskman URL).
    if [ -f "$qs_js" ] && grep -q "admin/system/diskman" "$qs_js"; then
        sed -i 's|admin/system/diskman|admin/system/mini-diskmanager|g' "$qs_js"
        echo "Patched quickstart index.js diskman -> mini-diskmanager link"
    fi

    # S20P: show system load on the quickstart System Info card. The upstream
    # quickstart backend reports cpuUsage/temp/memory but no load average;
    # append a small injector that fetches /proc/loadavg via the sysload
    # controller (admin/services/sysload/card/summary) and adds a load fact
    # next to uptime in both SystemInfo and SystemOverview renderings.
    if [ -f "$qs_app" ] && ! grep -q 's20p-load-fact' "$qs_app"; then
        cat "$BASE_PATH/files/S20P-WIFI-YES/usr/share/s20p/quickstart-load-inject.js" >> "$qs_app"
        echo "Appended S20P quickstart load injection"
    fi

    # S20P: explain ZRam size/algorithm in the system settings UI. The size
    # field is physical RAM occupied by the compressed cache (MB), with a
    # typical 2-3:1 ratio giving roughly 2-3x logical swap capacity.
    local sys_js="$BUILD_DIR/feeds/luci/modules/luci-mod-system/htdocs/luci-static/resources/view/system/system.js"
    if [ -f "$sys_js" ] && ! grep -q '占用内存空间大小' "$sys_js"; then
        python3 - "$sys_js" <<'PY'
import sys
p = sys.argv[1]
s = open(p, encoding='utf-8').read()
s = s.replace(
    'Size of the ZRam device in megabytes',
    '占用内存空间大小（MB，1MB=1048576字节）。ZRam把内存页压缩后存入这块空间，典型压缩比2-3:1，相当于约2-3倍逻辑swap。例如填994表示占用994MB物理内存作压缩缓存，可提供约2-3GB swap容量（实际取决于数据可压缩性）。当前2GB内存默认994MB（50%）')
s = s.replace(
    "_('ZRam Compression Algorithm')",
    "_('ZRam Compression Algorithm'),_('lzo-rle：速度快（默认）；zstd：压缩比更好、CPU占用稍高；lz4：介于两者之间')")
open(p, 'w', encoding='utf-8').write(s)
print('Patched ZRam descriptions')
PY
    fi

    # S20P: the USB-SATA bridge (ASMedia 174c:55aa) needs "smartctl -d sat";
    # diskman and mini-diskmanager otherwise report no SMART data for it.
    local dm_ctl="$BUILD_DIR/feeds/luci/applications/luci-app-diskman/luasrc/controller/diskman.lua"
    if [ -f "$dm_ctl" ] && ! grep -q '\-d sat' "$dm_ctl"; then
        sed -i 's|smartctl .. " -H -A -i|smartctl .. " -d sat -H -A -i|' "$dm_ctl"
        echo "Patched diskman controller smartctl -d sat"
    fi
    local dm_model="$BUILD_DIR/feeds/luci/applications/luci-app-diskman/luasrc/model/diskman.lua"
    if [ -f "$dm_model" ] && ! grep -q '\-d sat' "$dm_model"; then
        sed -i 's|smartctl .. " -H -A -i -n standby|smartctl .. " -d sat -H -A -i -n standby|' "$dm_model"
        echo "Patched diskman model smartctl -d sat"
    fi
    local mdm_js="$BUILD_DIR/feeds/custom_feed/luci-app-mini-diskmanager/htdocs/luci-static/resources/view/minidiskmanager.js"
    if [ -f "$mdm_js" ] && ! grep -q "smartctl.*-d.*sat.*devicePath" "$mdm_js"; then
        python3 - "$mdm_js" <<'PY'
import sys
p = sys.argv[1]
s = open(p, encoding='utf-8').read()
s = s.replace(
    "fs.exec('/usr/sbin/smartctl',['-H',devicePath])",
    "fs.exec('/usr/sbin/smartctl',['-H','-d','sat',devicePath])")
s = s.replace(
    "fs.exec('/usr/sbin/smartctl',['-A','-j',devicePath])",
    "fs.exec('/usr/sbin/smartctl',['-A','-j','-d','sat',devicePath])")
open(p, 'w', encoding='utf-8').write(s)
print('Patched mini-diskmanager smartctl -d sat')
PY
    fi

    # S20P: LuCI reboot button goes through safereboot.sh (stop writers,
    # cleanly unmount USB) instead of the plain ubus system reboot. The
    # patched handler shows the waiting modal first (the exec drops the
    # connection when the device actually reboots) and only reports an
    # error if safereboot exits non-zero without rebooting (e.g. abort).
    local rb_js="$BUILD_DIR/feeds/luci/modules/luci-mod-system/htdocs/luci-static/resources/view/system/reboot.js"
    if [ -f "$rb_js" ] && ! grep -q 'safereboot\.sh' "$rb_js"; then
        if ! python3 - "$rb_js" <<'PY'
import re, sys
p = sys.argv[1]
s = open(p, encoding='utf-8').read()
if "'require fs';" not in s:
    assert "'require rpc';" in s
    s = s.replace("'require rpc';", "'require rpc';'require fs';", 1)
# Source file is unminified (handleReboot: function(ev) { ... }) while the
# built file is minified (handleReboot:function(ev){...}); match either by
# regex and replace up to the matching closing brace.
m = re.search(r"handleReboot\s*:\s*function\s*\(ev\)\s*\{", s)
assert m, 'handleReboot not found'
i = s.find('{', m.start())
depth = 0
end = -1
for j in range(i, len(s)):
    if s[j] == '{':
        depth += 1
    elif s[j] == '}':
        depth -= 1
        if depth == 0:
            end = j
            break
assert end != -1, 'handleReboot closing brace not found'
new = ("handleReboot:function(ev){"
  "L.ui.showModal(_('Rebooting…'),[E('p',{'class':'spinning'},_('Waiting for device...'))]);"
  "window.setTimeout(function(){L.ui.showModal(_('Rebooting…'),[E('p',{'class':'spinning alert-message warning'},_('Device unreachable! Still waiting for device...'))]);},150000);"
  "L.ui.awaitReconnect();"
  "return fs.exec('/usr/bin/safereboot.sh',[]).then(function(res){if(res&&res.code===0){return;}L.ui.hideModal();L.ui.addNotification(null,E('p',_('The reboot command failed with code %d').format(res?res.code:-1)));}).catch(function(e){});"
  "}")
s = s[:m.start()] + new + s[end + 1:]
open(p, 'w', encoding='utf-8').write(s)
print('Patched LuCI reboot button -> safereboot.sh')
PY
        then
            echo "WARNING: LuCI reboot-button patch failed - rebase needed" >&2
        fi
    fi

    # argon base font is 0.975rem (15.6px vs bootstrap 13px); use 0.875rem
    # (14px). The sidenav brand title (1.8rem) overflows its column; use
    # 1.4rem. Match bare values: upstream ships both minified and formatted
    # variants of cascade.css and each value appears exactly once.
    local argon_css="$BUILD_DIR/feeds/custom_feed/luci-theme-argon/htdocs/luci-static/argon/css/cascade.css"
    if [ -f "$argon_css" ]; then
        if grep -q "0\.975rem" "$argon_css"; then
            sed -i 's/0\.975rem/0.875rem/g' "$argon_css"
            echo "Patched argon base font-size 0.975rem -> 0.875rem"
        fi
        if grep -q "1\.8rem" "$argon_css"; then
            sed -i 's/1\.8rem/1.4rem/g' "$argon_css"
            echo "Patched argon sidenav brand 1.8rem -> 1.4rem"
        fi
    fi

    # argon-config ships font_weight '600' (bold) as the default, both in the
    # uci config and the settings form default; normal is the sane default.
    local argon_cfg="$BUILD_DIR/feeds/custom_feed/luci-app-argon-config/root/etc/config/argon"
    if [ -f "$argon_cfg" ] && grep -q "font_weight '600'" "$argon_cfg"; then
        sed -i "s/option font_weight '600'/option font_weight 'normal'/" "$argon_cfg"
        echo "Patched argon default font_weight 600 -> normal"
    fi
    local argon_js="$BUILD_DIR/feeds/custom_feed/luci-app-argon-config/htdocs/luci-static/resources/view/argon-config.js"
    if [ -f "$argon_js" ] && grep -q "default = '600'\|o.default='600'" "$argon_js"; then
        sed -i "s/default = '600'/default = 'normal'/; s/o.default='600'/o.default='normal'/" "$argon_js"
        echo "Patched argon-config form default font -> normal"
    fi

    # smartdns 1.2025.47: git-repack tarball is on no mirror and its hash is
    # not reproducible across toolchains; fetch the commit tarball from
    # codeload instead (identical bytes everywhere). Self-retires when the
    # feed bumps the version (grep guard stops matching).
    local sd_mk="$BUILD_DIR/feeds/packages/net/smartdns/Makefile"
    if [ -f "$sd_mk" ] && [ -f "$BASE_PATH/patches/smartdns-codeload.patch" ] \
        && ! grep -q "codeload.github.com/pymumu/smartdns" "$sd_mk"; then
        (cd "$BUILD_DIR/feeds/packages/net/smartdns" && patch -p1 -N -r - -s < "$BASE_PATH/patches/smartdns-codeload.patch") \
            && echo "Applied smartdns codeload patch" \
            || echo "WARNING: smartdns-codeload.patch failed to apply cleanly - rebase needed" >&2
    fi
}


change_dnsmasq2full() {
    if ! grep -q "dnsmasq-full" $BUILD_DIR/include/target.mk; then
        sed -i 's/dnsmasq/dnsmasq-full/g' ./include/target.mk
    fi
}


fix_mk_def_depends() {
    sed -i 's/libustream-mbedtls/libustream-openssl/g' $BUILD_DIR/include/target.mk 2>/dev/null
    if [ -f $BUILD_DIR/target/linux/qualcommax/Makefile ]; then
        sed -i 's/wpad-openssl/wpad-mesh-openssl/g' $BUILD_DIR/target/linux/qualcommax/Makefile
    fi
}


fix_kconfig_recursive_dependency() {
    local file="$BUILD_DIR/scripts/package-metadata.pl"
    if [ -f "$file" ]; then
        sed -i 's/<PACKAGE_\$pkgname/!=y/g' "$file"
        echo "已修复 package-metadata.pl 的 Kconfig 递归依赖生成逻辑。"
    fi
}


update_default_lan_addr() {
    local CFG_PATH="$BUILD_DIR/package/base-files/files/bin/config_generate"
    if [ -f $CFG_PATH ]; then
        sed -i 's/192\.168\.[0-9]*\.[0-9]*/'$LAN_ADDR'/g' $CFG_PATH
    fi
}


remove_something_nss_kmod() {
    local ipq_mk_path="$BUILD_DIR/target/linux/qualcommax/Makefile"
    local target_mks=("$BUILD_DIR/target/linux/qualcommax/ipq60xx/target.mk" "$BUILD_DIR/target/linux/qualcommax/ipq807x/target.mk")

    for target_mk in "${target_mks[@]}"; do
        if [ -f "$target_mk" ]; then
            sed -i 's/kmod-qca-nss-crypto//g' "$target_mk"
        fi
    done

    if [ -f "$ipq_mk_path" ]; then
        sed -i '/kmod-qca-nss-drv-eogremgr/d' "$ipq_mk_path"
        sed -i '/kmod-qca-nss-drv-gre/d' "$ipq_mk_path"
        sed -i '/kmod-qca-nss-drv-map-t/d' "$ipq_mk_path"
        sed -i '/kmod-qca-nss-drv-match/d' "$ipq_mk_path"
        sed -i '/kmod-qca-nss-drv-mirror/d' "$ipq_mk_path"
        sed -i '/kmod-qca-nss-drv-tun6rd/d' "$ipq_mk_path"
        sed -i '/kmod-qca-nss-drv-tunipip6/d' "$ipq_mk_path"
        sed -i '/kmod-qca-nss-drv-vxlanmgr/d' "$ipq_mk_path"
        sed -i '/kmod-qca-nss-drv-wifi-meshmgr/d' "$ipq_mk_path"
        sed -i '/kmod-qca-nss-macsec/d' "$ipq_mk_path"

        sed -i 's/automount //g' "$ipq_mk_path"
        sed -i 's/cpufreq //g' "$ipq_mk_path"
    fi
}


update_affinity_script() {
    local affinity_script_dir="$BUILD_DIR/target/linux/qualcommax"

    if [ -d "$affinity_script_dir" ]; then
        find "$affinity_script_dir" -name "set-irq-affinity" -exec rm -f {} \;
        find "$affinity_script_dir" -name "smp_affinity" -exec rm -f {} \;
        install -Dm755 "$BASE_PATH/patches/smp_affinity" "$affinity_script_dir/base-files/etc/init.d/smp_affinity"
    fi
}


fix_hash_value() {
    local makefile_path="$1"
    local old_hash="$2"
    local new_hash="$3"
    local package_name="$4"

    if [ -f "$makefile_path" ]; then
        sed -i "s/$old_hash/$new_hash/g" "$makefile_path"
        echo "已修正 $package_name 的哈希值。"
    fi
}


apply_hash_fixes() {
    fix_hash_value \
        "$BUILD_DIR/package/feeds/packages/smartdns/Makefile" \
        "860a816bf1e69d5a8a2049483197dbebe8a3da2c9b05b2da68c85ef7dee7bdde" \
        "582021891808442b01f551bc41d7d95c38fb00c1ec78a58ac3aaaf898fbd2b5b" \
        "smartdns"

    fix_hash_value \
        "$BUILD_DIR/package/feeds/packages/smartdns/Makefile" \
        "320c99a65ca67a98d11a45292aa99b8904b5ebae5b0e17b302932076bf62b1ec" \
        "43e58467690476a77ce644f9dc246e8a481353160644203a1bd01eb09c881275" \
        "smartdns"
}


update_ath11k_fw() {
    local makefile="$BUILD_DIR/package/firmware/ath11k-firmware/Makefile"
    local url="https://raw.githubusercontent.com/VIKINGYFY/immortalwrt/f9b0ce7650fdcc7f4793256a3ae43c1132e2bc49/package/firmware/ath11k-firmware/Makefile"
    local expected_sha256="7cd7f6f77c9c8689e61d78a459545ad03a7f83224820155c0d4e5e88e31d47f8"
    local ipq60_target="$BUILD_DIR/target/linux/qualcommax/ipq60xx/target.mk"
    local ipq807_target="$BUILD_DIR/target/linux/qualcommax/ipq807x/target.mk"
    local tmp_mk actual_sha256

    if [ -d "$(dirname "$makefile")" ]; then
        echo "正在更新 ath11k-firmware Makefile..."
        tmp_mk=$(mktemp) || exit 1
        if ! curl_retry -fsSL -o "$tmp_mk" "$url"; then
            echo "错误：从 $url 下载 ath11k-firmware Makefile 失败" >&2
            rm -f "$tmp_mk"
            exit 1
        fi
        actual_sha256=$(sha256sum "$tmp_mk" | awk '{print $1}')
        if [ ! -s "$tmp_mk" ] || [ "$actual_sha256" != "$expected_sha256" ]; then
            echo "错误：ath11k-firmware Makefile SHA256 不匹配（预期 $expected_sha256，实际 $actual_sha256）" >&2
            rm -f "$tmp_mk"
            exit 1
        fi
        chmod 0644 "$tmp_mk"
        mv -f "$tmp_mk" "$makefile"

        if [ -f "$ipq60_target" ]; then
            sed -i 's/ath11k-firmware-ipq6018\([^-[:alnum:]_]\|$\)/ath11k-firmware-ipq6018-ddwrt\1/g' "$ipq60_target"
        fi

        if [ -f "$ipq807_target" ]; then
            sed -i 's/ath11k-firmware-ipq8074\([^-[:alnum:]_]\|$\)/ath11k-firmware-ipq8074-ddwrt\1/g' "$ipq807_target"
        fi

        if [ -f "$ipq60_target" ] || [ -f "$ipq807_target" ]; then
            echo "已同步 ipq60xx/ipq807x ath11k 固件依赖为 ddwrt 包名。"
        fi
    fi
}


change_cpuusage() {
    local luci_rpc_path="$BUILD_DIR/feeds/luci/modules/luci-base/root/usr/share/rpcd/ucode/luci"
    local qualcommax_sbin_dir="$BUILD_DIR/target/linux/qualcommax/base-files/sbin"
    local filogic_sbin_dir="$BUILD_DIR/target/linux/mediatek/filogic/base-files/sbin"

    if [ -f "$luci_rpc_path" ]; then
        sed -i "s#const fd = popen('top -n1 | awk \\\'/^CPU/ {printf(\"%d%\", 100 - \$8)}\\\'')#const cpuUsageCommand = access('/sbin/cpuusage') ? '/sbin/cpuusage' : 'top -n1 | awk \\\'/^CPU/ {printf(\"%d%\", 100 - \$8)}\\\''#g" "$luci_rpc_path"
        sed -i '/cpuUsageCommand/a \\t\t\tconst fd = popen(cpuUsageCommand);' "$luci_rpc_path"
    fi

    local old_script_path="$BUILD_DIR/package/base-files/files/sbin/cpuusage"
    if [ -f "$old_script_path" ]; then
        rm -f "$old_script_path"
    fi

    if [ -d "$BUILD_DIR/target/linux/qualcommax" ]; then
        install -Dm755 "$BASE_PATH/patches/cpuusage" "$qualcommax_sbin_dir/cpuusage"
    fi
    if [ -d "$BUILD_DIR/target/linux/mediatek" ]; then
        install -Dm755 "$BASE_PATH/patches/hnatusage" "$filogic_sbin_dir/cpuusage"
    fi
}


update_nss_pbuf_performance() {
    local pbuf_path="$BUILD_DIR/package/kernel/mac80211/files/pbuf.uci"
    if [ -d "$(dirname "$pbuf_path")" ] && [ -f $pbuf_path ]; then
        sed -i "s/auto_scale '1'/auto_scale 'off'/g" $pbuf_path
        sed -i "s/scaling_governor 'performance'/scaling_governor 'schedutil'/g" $pbuf_path
    fi
}


update_nss_diag() {
    local file="$BUILD_DIR/package/kernel/mac80211/files/nss_diag.sh"
    if [ -d "$(dirname "$file")" ] && [ -f "$file" ]; then
        \rm -f "$file"
        install -Dm755 "$BASE_PATH/patches/nss_diag.sh" "$file"
    fi
}


fix_compile_coremark() {
    local file="$BUILD_DIR/feeds/packages/utils/coremark/Makefile"
    if [ -d "$(dirname "$file")" ] && [ -f "$file" ]; then
        sed -i 's/mkdir \$/mkdir -p \$/g' "$file"
    fi
}



fix_tailscale_cleanup() {
    # Official tailscale init unconditionally runs "tailscaled --cleanup" in
    # start_service. Calling start while running then clears tailscale0/table 52
    # and breaks return TCP (BACKLOG B-005). Keep the S20P guard.
    local init="$BUILD_DIR/feeds/packages/net/tailscale/files/tailscale.init"

    [ -f "$init" ] || return 0
    if grep -q 'S20P: skip cleanup' "$init"; then
        echo "tailscale init already carries the S20P cleanup guard"
        return 0
    fi

    python3 - "$init" <<'PY'
from pathlib import Path
import sys
p = Path(sys.argv[1])
s = p.read_text()
old = "  /usr/sbin/tailscaled --cleanup\n"
new = ("  # S20P: skip cleanup while running (see BACKLOG B-005)\n"
       "  if ! pidof tailscaled >/dev/null 2>&1; then\n"
       "    /usr/sbin/tailscaled --cleanup\n"
       "  fi\n")
if old not in s:
    print("WARNING: tailscale cleanup line not found; init unchanged")
    sys.exit(0)
p.write_text(s.replace(old, new, 1))
print("patched tailscale cleanup guard")
PY
}

fix_luci_edge_cases() {
    # Tailscale reports Health=["Tailscale is stopped."] while logged out. The
    # service status already says LOGGED OUT, so suppress the redundant health
    # banner unless the daemon is actually running.
    local ts_js="$BUILD_DIR/feeds/luci/applications/luci-app-tailscale-community/htdocs/luci-static/resources/view/tailscale.js"
    if [ -f "$ts_js" ] && ! grep -q "status.health != '' && status.status == 'running'" "$ts_js"; then
        python3 - "$ts_js" <<'PY'
from pathlib import Path
import sys
p = Path(sys.argv[1])
s = p.read_text()
old = "if (status.health != '') {"
new = "if (status.health != '' && status.status == 'running') {"
if old in s:
    p.write_text(s.replace(old, new, 1))
    print("patched Tailscale health banner")
PY
    fi

    # Lucky's core validator rejects group-writable directories even when the
    # group is root. This firmware ships /usr and /usr/bin as root:root 775, so
    # allow that specific case while still rejecting other/group-writable dirs.
    local lucky_core="$BUILD_DIR/feeds/custom_feed/luci-app-lucky/root/usr/lib/lua/luci/lucky_core.lua"
    if [ -f "$lucky_core" ] && ! grep -q 'S20P: allow root-group writable' "$lucky_core"; then
        python3 - "$lucky_core" <<'PY'
from pathlib import Path
import sys
p = Path(sys.argv[1])
s = p.read_text()
old = 'return st and st.uid == 0 and st.modestr:sub(5, 5) == "-" and st.modestr:sub(8, 8) == "-"'
new = 'return st and st.uid == 0 and (st.modestr:sub(5, 5) == "-" or st.gid == 0) and st.modestr:sub(8, 8) == "-" -- S20P: allow root-group writable'
if old not in s:
    raise SystemExit("Lucky root_managed pattern not found")
p.write_text(s.replace(old, new, 1))
print("patched Lucky root-group permission check")
PY
    fi

    # Cloudflared's tunnel page rejects the whole view when cert.pem is absent
    # (normal before login), and its log page throws an unhandled rejection when
    # the log file does not exist. Render a friendly message instead.
    local cf_dir="$BUILD_DIR/feeds/luci/applications/luci-app-cloudflared/htdocs/luci-static/resources/view/cloudflared"
    local cf_tunnels="$cf_dir/tunnels.js"
    local cf_log="$cf_dir/log.js"
    if [ -f "$cf_tunnels" ] && ! grep -q 'S20P: friendly tunnel list error' "$cf_tunnels"; then
        python3 - "$cf_tunnels" <<'PY'
from pathlib import Path
import sys
p = Path(sys.argv[1])
s = p.read_text()
s = s.replace("'require fs';\n", "'require fs';\n\n// S20P: friendly tunnel list error\nlet loadError = null;\n", 1)
old = """\treturn fs.exec(command, commandArgs).then(function (res) {
\t\tif (res.code === 0) {
\t\t\treturn JSON.parse(res.stdout);
\t\t} else {
\t\t\tthrow new Error(res.stdout + ' ' + res.stderr);
\t\t}
\t});"""
new = """\treturn fs.exec(command, commandArgs).then(function (res) {
\t\tif (res.code === 0) {
\t\t\treturn JSON.parse(res.stdout);
\t\t} else {
\t\t\tthrow new Error(res.stdout + ' ' + res.stderr);
\t\t}
\t}).catch(function (err) {
\t\tloadError = String(err.message || err);
\t\treturn [];
\t});"""
if old not in s:
    raise SystemExit("Cloudflared tunnels pattern not found")
s = s.replace(old, new, 1)
old = "\t\tvar tunnels = data[0];\n"
new = """\t\tvar tunnels = data[0];
\t\tif (loadError) {
\t\t\treturn E('div', { 'class': 'cbi-section' }, [
\t\t\t\tE('h3', {}, _('Tunnels')),
\t\t\t\tE('p', {}, _('无法获取隧道列表：') + loadError)
\t\t\t]);
\t\t}
"""
if old not in s:
    raise SystemExit("Cloudflared render pattern not found")
s = s.replace(old, new, 1)
p.write_text(s)
print("patched Cloudflared tunnels error handling")
PY
    fi
    if [ -f "$cf_log" ] && ! grep -q 'S20P: ignore missing cloudflared log' "$cf_log"; then
        python3 - "$cf_log" <<'PY'
from pathlib import Path
import sys
p = Path(sys.argv[1])
s = p.read_text()
old = """\t\t\t\treturn info;
\t\t\t});
\t\t});"""
new = """\t\t\t\treturn info;
\t\t\t}).catch(function (err) {
\t\t\t\t// S20P: ignore missing cloudflared log
\t\t\t\treturn '';
\t\t\t});
\t\t});"""
if old not in s:
    raise SystemExit("Cloudflared log pattern not found")
p.write_text(s.replace(old, new, 1))
print("patched Cloudflared missing-log handling")
PY
    fi
}


update_ddns_scripts() {
    # ddns-scripts is a file-only package (no PKG_SOURCE), so the 2.8.7
    # update must replace its files/ tree, not just the version string.
    # The package is vendored in wrt_core/packages/ddns-scripts.
    local src="$BASE_PATH/packages/ddns-scripts"
    local dst="$BUILD_DIR/feeds/packages/net/ddns-scripts"

    [ -d "$src" ] || return 0
    [ -d "$dst" ] || return 0

    if grep -q '^PKG_VERSION:=2.8.7' "$dst/Makefile" 2>/dev/null; then
        echo "ddns-scripts already at 2.8.7"
        return 0
    fi

    rm -rf "$dst"
    cp -a "$src" "$dst"
    echo "Updated ddns-scripts to $(grep '^PKG_VERSION:=' "$dst/Makefile" | cut -d= -f2)"
}


update_dnsmasq_conf() {
    local file="$BUILD_DIR/package/network/services/dnsmasq/files/dhcp.conf"
    if [ -d "$(dirname "$file")" ] && [ -f "$file" ]; then
        sed -i '/dns_redirect/d' "$file"
    fi
}


add_backup_info_to_sysupgrade() {
    local conf_path="$BUILD_DIR/package/base-files/files/etc/sysupgrade.conf"

    [ -f "$conf_path" ] || return 0

    # Append, never overwrite: this file is the sysupgrade backup allow-list.
    # Keep user data that is not covered by the default /etc backup.
    local path
    for path in \
        /etc/AdGuardHome.yaml \
        /etc/easytier \
        /etc/lucky/ \
        /etc/ddns \
        /etc/iptv-channels.txt \
        /etc/hotplug.d/iface \
        /etc/notify.conf \
        /root/luci-public-password.txt \
        /etc/config/scriptmgr \
        /etc/scripts \
        /opt/share/iptv
    do
        grep -qxF "$path" "$conf_path" 2>/dev/null || printf '%s\n' "$path" >>"$conf_path"
    done
}
