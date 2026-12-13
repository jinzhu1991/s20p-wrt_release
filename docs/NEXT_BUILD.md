# S20P 下一版固件梳理（稳定性修订版）

更新时间：2026-12-10

## 2026-12-10 运行时修复（已部署真机，待并入下一次构建）

- **移除 igmpproxy 组件**：路由器 IPTV 走 udpxy 组播转单播（udpxy 自己在 pppoe-iptv 上订组），下游 IGMP 代理完全多余；igmpproxy 在 br-lan 监听下游加入时，Fnos 的 SSDP/mDNS 短命路由过期删除会触发 igmpproxy 0.4 段错误（rc=139）反复重启，且无任何业务收益。已从 deconfig、build.sh 必需包校验、README、overlay 中移除 igmpproxy/igmpproxy-guard 及其 uci-defaults/hotplug/init/wrapper 文件。真机验证：停用状态下 udpxy 拉流 200、9 秒 13.3MB。如将来需要直接组播客户端，再手动装包。
- **channel_sync Fake-IP 误拒修复**：系统解析经 Clash Fake-IP 返回 198.18/15，脚本公网地址校验误拒全部源。改为经公共 DNS（223.5.5.5/119.29.29.29）取真实地址校验，并用 curl `--resolve` 钉住校验过的 IP（同时消除 TOCTOU）。真机验证：两源返回真实 Cloudflare/Fastly 地址且放行，私网地址仍拒绝。
- **DDNS 告警合并去重**：provider-error 与 dns-mismatch 在 IPv6 前缀轮换时交替出现，按状态变化逐次通知刷屏。非 ok 状态合并为同一故障期，仅故障期开始与每 6 小时重发通知（状态文件仍逐次记录）。
- **Samba 让出主浏览器**：路由器 nmbd 与 Fnos 抢 `WORKGROUP<1d>`（模板注入 `local/domain/preferred master = no`，`94-samba-master-off`）；nmbd 保留自身名字注册，Fnos 为唯一主浏览器，双方共享可用。
- **tailscaled 日志丢弃**：procd stdout/stderr 参数无法丢弃输出（0=继承 syslog 管道），改由 `tailscaled-wrap.sh` 按 UCI `log_stdout/log_stderr` 重定向到 /dev/null（构建补丁在 `target_fixes.sh`；97 号 uci-defaults 默认置 0）。真机验证：fd 指向 /dev/null、logread 20 秒零增长、直连 ping 正常。

**最终状态：v1.1.0 已构建并验证完成，SHA256 `fb7ac9f4b5bddd59f84befdb95ec5570b65202d700957d12565ebf683d1dac2d`，git `73c2692`。发布说明见 `docs/RELEASE_v1.1.0.md`。**

## 2026-12-09 调整（下一次构建）

- **OAF/appfilter 移除**：不再编译/安装 `luci-app-oaf`、`appfilter`、`kmod-oaf`；设备级管控改用系统自带“局域网设备管理/使用管理”。QuickStart 的“家长控制”入口已改为跳转自带设备管理页。
- **WOL Ultra 移除**：不再安装 `luci-app-wolultra`；只保留标准 `luci-app-wol` + `etherwake`，供手动唤醒和安卓 App 使用。需要定时唤醒时用自定义脚本/Cron。
- **新增 scriptmgr**：`服务 → 脚本与触发器`，支持持久化脚本、Cron、开机/WAN/LAN/USB/按键触发器、独立日志、超时和并发锁。见 `docs/SCRIPT_CRON_TRIGGERS.md`。
- 相关文件：`wrt_core/files/S20P-WIFI-YES/{usr/bin/scriptmgr,etc/init.d/scriptmgr,etc/hotplug.d/...,usr/lib/lua/luci/...}`；`sysupgrade.conf` 增加 `/etc/config/scriptmgr`、`/etc/scripts`。
- **刷机后自动恢复（真机已验证）**：2026-12-09 真机反馈，刷入 v1.1.0 后自动恢复设置，设备直接启动，未出现需要手工救场的情况。下一版把“刷后自动恢复 + 服务自检”列为硬性验收项：WAN/LAN、Tailscale、frps、ttyd、OpenClash、标准 WOL、scriptmgr、备份/通知。
- **P0 守护脚本（2026-12-09 真机已验证）**：DDNS 改为变化才更新（`force_update=0`）+ `ddns-health.sh`；新增 `service-watchdog.sh`（Tailscale/frps/ttyd/OpenClash/scriptmgr/cron/标准 WOL）和 `openclash-guard.sh`（配置快照 + 致命日志通知）。见 `docs/P0_GUARDS_20261209.md`。
- **公网 LuCI（2026-12-09 真机已验证）**：`nginx-ssl` 只监听 <https-luci-port>，HTTPS + Basic Auth + fail2ban；<ddns-provider-b> 用 Let's Encrypt DNS-01（RSA/YR2 链），<ddns-provider-a> 用 10 年自签证书（家宽 <http-port>/<https-port> 被封、3322 无 DNS API）；两个域名都过 Basic Auth/fail2ban。见 `docs/PUBLIC_LUCI_20261209.md`。
- **FastNet 预装 + <https-luci-port> 同源嵌入（2026-12-09 真机已验证）**：FastNet 0.8.10 二进制构建时从 KoolCenter 下载并 SHA256 校验；LuCI 页面、QuickStart 卡片、nginx <https-luci-port> 同源 location 进 overlay。FastNet 只监听 `127.0.0.1:<fastnet-backend-port>`，首页测速 iframe 走 `https://host:<https-luci-port>/webui/`，不新增 8444、不开放 <fastnet-backend-port>；FastNet 路径仅 LAN/Tailscale，公网 LuCI 不受影响。见 `docs/PUBLIC_LUCI_20261209.md`。
- **稳定性修订（2026-12-09 已部署真机，待下一版构建）**：
  - 备份、恢复、USB 切换、安全重启共用维护锁；Cron 写入串行化。
  - mixed 备份仅恢复配置时过滤数据成员；恢复任务显示真实状态/日志，失败不假报重启。
  - USB 模式切换检查返回值并回滚；频道/EPG 下载限大小、限空间、禁重定向并流式处理。
  - Lucky 与活跃源码固定提交/哈希；OpenWrt snapshot APK 增加 base/kernel/kmod ABI 守卫。
  - 修正 `compile_base.config` 反向覆盖标准 WOL 的问题，并增加必需包构建校验。
  - 新增 `zram-swap`；OpenClash Geo/ASN 更新改为手动，并支持用 `openclash-data` 将数据目录迁到 USB；移除 AxonHub。见 `docs/STORAGE_AND_SWAP.md`。
  - 公网 LuCI 管理页/备份页/脚本管理改为 root 校验 + 写操作仅 POST；修复 scriptmgr 日志 XSS；FastNet 卡片按 Origin 校验并在 nginx 层限制为 LAN/Tailscale。
  - Tailscale 迁移保留运行时安全/DNS/路由状态；路由守护精确校验并恢复 peer 子网路由。
  - reachability 使用 flock 和配置代次；通知队列串行、有限重试并支持死信。
  - 新增 `CI Tests` 工作流和对应回归测试。

历史记录（v1.0.2 → v1.1.0 梳理）：
当前真机：ImmortalWRT SNAPSHOT `r0-2800922`，内核 `6.18.60`
当前仓库：`d5d3cb8`，v1.0.1 之后的修复尚未构建

## 1. 结论

下一版建议定位为 **v1.0.2 稳定收口版**：

- 上游固定到已验证的 `2800922`，不再追 HEAD。
- 把 QuickStart、Tailscale、可达性、nlbwmon、igmpproxy、LinkEase 关闭等已有改动真正带进镜像。
- 把目前只存在于真机 `/usr/bin`、`/www`、`/root` 的 IPTV/守护脚本补进构建。
- USB 2.0/3.0 切换同步加入，默认 USB 3.0；切换走 xHCI 端口 disable，先卸盘再切换。
- 先保证“干净刷机 + 保留配置升级”都不会丢 IPTV、定时任务和守护脚本。

## 2. P0：不解决不能构建/刷机

### P0-1 上游 pin（已修复）

现状：

- `compilecfg/S20P-WIFI-YES.ini` 没有 `COMMIT_HASH`。
- `pre_clone_action.sh` 只把 `COMMIT_HASH` 写进缓存指纹，不 checkout。
- `repo.sh` 虽然有 checkout，但浅克隆可能没有目标 commit。
- 当前真机是 `2800922`；本次已 checkout `2800922`，远端 HEAD `3f9c8f9` 不再自动跟进。

修改：

- `COMMIT_HASH=28009224876232b35ce495aca19c4cc61f50072c`
- `EXPECTED_KERNEL=6.18`
- `pre_clone_action.sh`：clone 后 `fetch --depth 1 origin <commit>`，checkout，`repo_flag` 写实际 HEAD。
- `repo.sh`：pinned 时 fetch/checkout，不再先 reset/pull 到 HEAD。
- `detect_upstream_changes.sh`：把 `wrt_core/files/**` 也纳入指纹，否则卡片/脚本改动不会触发 Upstream Watch 构建。

### P0-2 构建覆盖层旧文件（已修复）

`owrt/files` 是 gitignore 目录，`build.sh` 只做 `cp -a`，不清理。当前还留着：

```text
owrt/files/etc/hotplug.d/iface/99-wanb-mwan3-route
```

下一版会把这个已撤销的双 WAN 脚本带进镜像。

修改：

- 复制前 `rm -rf "$BUILD_DIR/files"`。
- `update.sh clean_up` 也清一次，防止其他入口复用旧目录。
- 构建后检查 rootfs 不含 `99-wanb-mwan3-route`、`mwan3-pre`。

### P0-3 IPTV/守护脚本不在固件里（已补）

以下文件目前只在真机 overlay，`sysupgrade` 不会恢复，干净刷机后全部丢失：

```text
/usr/bin/iptvguard.sh
/usr/bin/netguard.sh
/usr/bin/notify.sh
/usr/bin/ts-route-fix
/usr/bin/channel_sync.py
/usr/bin/epg_update.sh
/usr/bin/iptvcheck.sh
/usr/bin/logdir
/usr/bin/safereboot.sh
/etc/init.d/ysp-live
/www/iptv/iptv.m3u
```

影响：

- IPTV 源地址不会自动对齐 udpxy。
- WAN/OpenClash/USB 异常没有 netguard 兜底。
- EPG/频道同步/每日检查 cron 会报“command not found”。
- M3U 入口 404。
- ysp-live 的 5 个央视频道失效。

修改：

- 把上述脚本加入 `wrt_core/files/S20P-WIFI-YES/` 对应路径。
- 增加默认 `/etc/crontabs/root` 和 `/etc/rc.local`（只放必要任务）。
- `ysp-live` init 增加 `[ -f /opt/ysp/src/ysp-live.py ] || exit 0`，避免源码缺失时 crash loop。
- 构建增加 `CONFIG_PACKAGE_python3=y`（ysp-live、channel_sync、epg_update 需要）和 `CONFIG_PACKAGE_smartmontools=y`（netguard 的 SSD 健康检查需要）。

### P0-4 IPTV 模板/池子不能提交到公开仓库（已迁 /opt）

`/root/iptv.template.m3u` 和 `/etc/channel_pool.json` 含大量 `migutoken`、`wsSecret`、`msisdn`、会话 ID 等敏感参数。仓库是 **public**，不能直接复制。

修改：

- 私有数据迁到 `/opt/share/iptv/`：
  - `/opt/share/iptv/iptv.template.m3u`
  - `/opt/share/iptv/channel_pool.json`
- 修改脚本路径：
  - `channel_sync.py`：`PLAYLIST`、`POOL_FILE`
  - `epg_update.sh`：`TPL`
  - `/www/iptv/iptv.m3u`：`TEMPLATE`
- 真机用兼容软链过渡：
  - `/root/iptv.template.m3u -> /opt/share/iptv/iptv.template.m3u`
  - `/etc/channel_pool.json -> /opt/share/iptv/channel_pool.json`
- 仓库只放脚本和一个无 token 的占位模板，不放开源播放列表。
- `/opt` 是独立 ext4 分区，sysupgrade 不会清空；但重刷分区/换盘前要单独备份 `/opt/share/iptv`。

### P0-5 sysupgrade 备份清单被覆盖（已修）

`target_fixes.sh` 的 `add_backup_info_to_sysupgrade()` 目前直接覆盖 `/etc/sysupgrade.conf`，只留：

```text
/etc/AdGuardHome.yaml
/etc/easytier
/etc/lucky/
```

真机实际还需要：

```text
/etc/ddns
/etc/iptv-channels.txt
/etc/hotplug.d/iface
/etc/notify.conf
/etc/channel_pool.json
/opt/share/iptv
```

修改：

- 改为 append + 去重，不覆盖已有条目。
- `/etc/notify.conf` 含 webhook，只进备份，不进镜像；镜像放 `notify.conf.example`。
- `/www/iptv/iptv.m3u` 是固件文件，不需要备份；模板/池子走 `/opt`。

### P0-6 文档仍是双 WAN/mwan3（已更新）

需要同步：

- `README.md`：移除 mwan3 + syncdial、wanb 路由说明。
- `BUILD_CHECKLIST.md`：移除 mwan3 包检查、wan/wanb 验收。
- `docs/FLASH_GUIDE.md`：删除/标记双 WAN 章节，更新备份路径和 v1.0.2。
- `docs/TEST_EXECUTION.md`、`docs/VALIDATION.md`：在顶部标注“mwan3/wanb 测试为 2026-12-05 前历史记录”。
- `docs/BACKLOG.md`：关闭 B-003、B-004、B-008、B-009、B-018、B-019、B-024；B-001 延后。

## 2.1 已落地（2026-12-07）

- 上游固定 `2800922`，`pre_clone_action.sh` / `repo.sh` 已改为 fetch+checkout，`EXPECTED_KERNEL=6.18`。
- `build.sh` / `update.sh` 构建前清空 `owrt/files`，避免旧 `99-wanb-mwan3-route` 混入。
- 已加入 `iptvguard.sh`、`netguard.sh`、`notify.sh`、`ts-route-fix`、`channel_sync.py`、`epg_update.sh`、`iptvcheck.sh`、`logdir`、`safereboot.sh`、`temp-alert.sh`、`wan_diag.sh`、`ysp-live` init、`/www/iptv/iptv.m3u`、默认 crontab/rc.local。
- IPTV 模板/池子已迁到 `/opt/share/iptv`，仓库不含 token；真机 M3U 878 行正常。
- `notify.sh` 增加 `--test`、失败队列和 `--flush` cron；真机测试 HTTP 200，失败入队验证通过；新增 LuCI `系统 → 通知渠道` 页面（保存 webhook、保存并测试）。
- USB 模式：`usb-mode` + LuCI 页面，默认 `usb3`；真机 `5000 ↔ 480` 切换、自动卸盘/回挂、aria2/Samba 恢复验证通过。
- `target_fixes.sh` 的 sysupgrade 备份清单改为追加，包含 `/etc/notify.conf`、`/opt/share/iptv` 等。
- **DDNS**：`ddns-scripts` 以本地覆盖包升级到 **2.8.7**（`wrt_core/packages/ddns-scripts`，构建时由 `update_ddns_scripts` 替换 feed）；`get_v4.sh` / `get_v6.sh` 保持 **手动可选脚本源**，默认 `ip_source=network` 不变；说明见 `docs/DDNS.md`。
- **备份 v2（2026-12-07）**：支持每天/每周/每月/自定义 cron（默认 04:00，避开 03:12 safereboot），内容可选 config/Docker/opt/IPTV/自定义路径，保留份数、位置、排除；增加 1GB 空间检查、`/var/run/router-backup.lock` 锁与 stale 锁恢复；safereboot 检测到备份锁会等待/放弃重启。LuCI 页面已接入。
- **备份 v3 / 自动恢复（2026-12-08）**：归档写入 `/s20p-backup.manifest`（`MODE`、`DATA_PATHS`）；`router-restore --full` 自动解包 `/opt`、Docker 卷、IPTV 和自定义路径，恢复前停止 Docker/Samba/aria2，数据归档中的系统路径会被拒绝；LuCI 备份列表新增“同时恢复数据”。旧备份自动退化为只恢复配置。
- **通知签名（2026-12-08）**：`WEBHOOK_SECRET` 原生支持钉钉加签（毫秒时间戳 + URL 签名）和飞书签名校验（秒时间戳 + body 签名）；签名失败记为 `sign-error` 并入队。镜像内置 `/etc/notify.conf` 默认模板（600），页面增加“签名密钥”。
- **版本标识（2026-12-08）**：`build.sh` 构建前执行 `tools/stamp-release.sh`，写入 `DISTRIB_RELEASE='S20P-v1.1.0'`、构建时间、git commit；新增 `/etc/s20p-release` 与 `s20p-version`，刷机后可直接核对版本。
- **OpenClash include 稳定化（2026-12-08）**：删除一次性 `96-openclash-include-clean`，改为 `openclash-include` 服务：禁用时移除 `firewall.openclash`，启用时补回 include 文件；开机后 30 秒内复查，规避 OpenClash 自己的清理竞态。
- **LuCI 界面验收修复（2026-12-08）**：Playwright 真实浏览器巡检 123 个页面；修复通知空 URL 误报、Tailscale 旧配置状态误显示、Cloudflared 缺证书/日志抛错、Lucky 权限误判；启用 BusyBox `hostname` applet。记录见 `docs/LUCI_UI_TEST.md`。
- **通知 v3（2026-12-07）**：支持 Mattermost/Slack/Discord/飞书/钉钉/Gotify/ntfy/自定义模板，自定义 Header/代理；2xx + 错误体（errcode/code/ok=false）判失败并入队；`notify.log` 5MB 轮转。LuCI 页面已接入。
- **P0（2026-12-07）**：ttyd 冷启动/WAN 抖动由 `/etc/hotplug.d/iface/99-ttyd` 自动重启；QuickStart 防火墙 include 预注册；OpenClash include 缺失文件清理；`logdir/channel_sync/netguard/usb-mode/safereboot` 识别 `/mnt/sda1`。
- **Tailscale 切官方 feed（2026-12-08）**：从 custom_feed 移除 `tailscale`，使用官方 feed **1.104.6**；`target_fixes.sh` 的 `fix_tailscale_cleanup` 给官方 init 补回 B-005 的 cleanup 保护。`luci-app-tailscale-community` 继续使用。
- **feed 固定（2026-12-08）**：`wrt_core/feeds.lock` 固定官方 feed commit；`wrt_core/custom_feed.lock` 固定 custom feed 各仓库 commit；`pin_feeds` 在 `feeds update` 前写入 `^commit`，`pin_repo_to_commit` 在 clone 后 checkout 指定 commit。
- **frp 暂不切官方（2026-12-08）**：真机使用 `/var/etc/frps.ini` 旧 INI 配置（<frp-port>/<frp-p2p-port>/<frps-dashboard-port>/token），官方 0.71.1 只读 UCI/TOML；直接切会丢配置。保留 custom frp 0.70.1，迁移任务见 BACKLOG。
- 真机 USB 备份：`/mnt/sd/s20p-backup-20261207/`（pre/post-migration、openclash、docker、sysupgrade、SHA256SUMS）。

## 3. P1：建议一起做

1. **taskplan status**：加 `EXTRA_COMMANDS="status"` + `EXTRA_HELP`，让 `/etc/init.d/taskplan status` 返回 `running/disabled`。
2. **FastNet**：下一版预装。二进制 0.8.10 构建时从 KoolCenter 下载并 SHA256 校验；LuCI 页面、QuickStart 卡片、<https-luci-port> 同源 location 进 overlay；FastNet 只监听 `127.0.0.1:<fastnet-backend-port>`，不启用 LinkEase 服务。
3. **WAN 暴露面**：保留配置升级会保留 <frp-port>/<frp-tunnel-port>/<aria2-port>-<aria2-port-end>/<frp-p2p-port>/<tailscale-port>/<ipsec-port>；FastNet <fastnet-backend-port> 已关闭，干净刷机不会自动生成这些历史规则。需要决定是否加一个默认 firewall uci-defaults，或只写文档。
4. **ysp-live**：`/opt/ysp` 持久化，补 init + python3；如果 `/opt` 被清空，服务应安静退出，不 crash loop。
5. **备份任务**：`backup.main.enabled=0`，当前只有手动备份。决定是否改为每天 03:00 自动备份到 `/opt/backup` 或 `/mnt/sd`。
6. **nlbwmon 周期**：`database_interval=2026-12-01/30` 是固定日期，跨月/跨年可能显示奇怪；可改回 `1` 或动态月份，但先观察，不是刷机阻塞项。
7. **DDNS**：已决定升级 `ddns-scripts` 到 **2.8.7**（本地覆盖包）；`get_v4.sh`/`get_v6.sh` 作为**手动可选脚本源**，默认 `ip_source=network` 不变。说明见 `docs/DDNS.md`。B-007 的 warning 来自重拨后本地 DNS 仍旧，不阻塞。
8. **smartdns / hd-idle / lucky**：保留包但默认 disabled，文档写清楚，避免误判为故障。

## 4. P2：下一版再做

- **B-001 USB 2.0/3.0 切换**：已实现 `usb2-port1/disable` 切换，默认 3.0；真机验证 5000↔480 可逆。
- **B-003 IPTV hotplug/ts-route-fix**：现在由 `igmpproxy-guard` + `tailscale-route-guard` + `iptvguard` 覆盖，可关闭为“已被替代”。
- **Tailscale accept_routes**：当前只使用 `HOST_LAN_IP/24`；`10.0.1.0/24` 已从控制面板移除。
- **nlbwmon 周期标签**：需要改 timing.c 或接受 UTC 偏差。
- **每日 03:12 重启**：保留 `safereboot.sh` 则更安全；不需要就移除 cron。

## 5. 构建步骤

```bash
# 1. 本地静态检查
./build.sh S20P-WIFI-YES config_preview
./build.sh S20P-WIFI-YES debug

# 2. 检查 .config
grep -E 'COMMIT_HASH|EXPECTED_KERNEL' wrt_core/compilecfg/S20P-WIFI-YES.ini
grep -E 'CONFIG_PACKAGE_(quickstart|quickstart-netpolicy|tailscale|nlbwmon|igmpproxy|python3|smartmontools|curl|ca-bundle|nginx-ssl|fail2ban|acme-acmesh|acme-acmesh-dnsapi|openssl-util)' owrt/.config

# 3. 检查覆盖层没有旧文件
find owrt/files -name '*wanb*' -o -name '*mwan3*'

# 4. 云编译（只 Build，不 Release）
#    Actions → Build WRT → S20P-WIFI-YES
```

产物检查：

- 镜像名含 `supergateway_s20p`
- manifest 含 `quickstart`、`quickstart-netpolicy`、`tailscale`、`nlbwmon`、`igmpproxy`、`python3`、`smartmontools`
- rootfs 含新增脚本、`/www/iptv/iptv.m3u`、`/etc/init.d/ysp-live`
- rootfs 含公网 LuCI：`/etc/nginx/conf.d/{00-http.conf,<ddns-provider-a>.conf,luci-common.locations,luci-hsts.locations}`、`/usr/bin/luci-public-cert`、`/usr/bin/luci-<ddns-provider-a>-cert`、`/usr/bin/luci-public-passwd`、`/etc/fail2ban/jail.d/luci.conf`、`/etc/uci-defaults/95-luci-public`
- rootfs 含 FastNet：`/usr/sbin/FastNet`（构建时下载）、`/etc/init.d/fastnet`、`/etc/config/fastnet`（host=127.0.0.1）、`/usr/lib/lua/luci/controller/fastnet.lua`、`/usr/lib/lua/luci/model/fastnet/card.lua`、`/usr/share/fastnet/quickstart/fastnet.json`、`/www/luci-static/fastnet/quickstart/*`、`/etc/nginx/conf.d/luci-common.locations`（<https-luci-port> 同源 FastNet location）
- rootfs 不含 `99-wanb-mwan3-route`
- `/etc/sysupgrade.conf` 含 P0-5 条目
- `repo_flag` / 构建日志显示实际 checkout `2800922`

## 6. 真机验证

刷机前：

- 新备份：`/opt/share/s20p-backup/sysupgrade-final-20261207-154626.tar.gz`
- 额外备份 `/opt/share/iptv`、`/opt/ysp`、`/etc/notify.conf`、`/etc/openclash`、Docker 数据。

刷机后：

```text
基础       WAN/LAN/DNS/NTP/LuCI/SSH
单 WAN     只有 pppoe-wan 默认路由，无 mwan3
IPTV       pppoe-iptv 有 IP；udpxy 拉流 200；igmpproxy + guard running
守护       iptvguard/netguard/tailscale-route-guard/igmpproxy-guard running
QuickStart 三张卡：fastnet（如已装）、reachability、tailscale
Tailscale  TAILSCALE_ROUTER_IP 可达；table 52 路由存在
Docker     dockerd running，data-root /opt/docker
存储       /mnt/sd、/opt 挂载正常；USB 无新 offline
nlbwmon    periods 有当前周期
定时任务   crontab 含 iptvguard/netguard/channel_sync/epg_update/iptvcheck
ysp-live   8767 监听，5 个频道可拉流（/opt/ysp 存在时）
WAN 端口   8897/<fastnet-backend-port>/8444 不再放行；<aria2-port>-<aria2-port-end> 按需保留；LuCI 公网入口为 <https-luci-port>
公网 LuCI  https://<ddns-primary>:<https-luci-port> 证书有效；https://<ddns-backup>:<https-luci-port> 自签可继续；两者 401→200
fail2ban   两个 jail active；错误 Basic Auth 5 次后 nftables drop <https-luci-port>
FastNet    127.0.0.1:<fastnet-backend-port> 监听；Tailscale https://<ddns-primary>:<https-luci-port>/webui/ 200；公网 /webui/ 403；8444/<fastnet-backend-port> 不对公网
```

## 7. 需要确认

1. 下一版按 **v1.0.2 稳定版**，USB 切换同步加入，默认 USB 3.0。
2. IPTV 模板/池子按 `/opt/share/iptv` 私有持久化，脚本进固件。
3. FastNet 改为预装（构建时下载 0.8.10 二进制 + overlay），不再依赖 iStore。
4. 每日 03:12 `safereboot` 保留。
5. WAN `<ipsec-port>/udp` IPSec 保留。
6. 干净刷机默认 WAN 规则暂不硬编码，保留配置升级沿用现有规则；文档记录。
