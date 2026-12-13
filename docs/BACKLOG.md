# 构建待办 / 需求记录

记录尚未进入固件、但已确认要在后续构建中实现的需求。

---

## B-001 USB 2.0 / 3.0 速率切换管理（2026-12-07 已实现并真机验证，下一版内置）

- **登记日期**：2026-12-04
- **优先级**：中
- **来源**：真机 USB 存储反复掉线排查

### 背景 / 现状（2026-12-04 实测）

```
USB 控制器   usb@11200000（xhci-mtk）
当前速率     USB 3.0 SuperSpeed 5000 Mbps（根 hub 20000）
外接设备     SD Card Reader（读卡器 + 58.4G SD 卡）
掉线         dmesg "device offline error" 94 次并持续增长
日志特征     USB disconnect → new SuperSpeed USB device（反复）
```

判断：读卡器在 USB3 下供电/接触不稳导致掉线。需要给用户一个**可切换 USB 2.0 / 3.0** 的管理入口，降速以提升稳定性。

### 需求

1. LuCI 增加“USB 速率模式”选项：`自动 / 强制 USB 2.0 / 强制 USB 3.0`。
2. 配置持久化（UCI），重启后保持。
3. 切换后无需重刷固件，重载/重启 USB 控制器即可生效。
4. 默认保持 `自动`（不改变现有行为）。

### 实现方案（历史草案，实际实现见下）

- **首选：DTS + 运行时脚本组合**
  - DTS 给 `usb@11200000` 增加 `maximum-speed` 可选项，或保留默认并在启动脚本中通过 sysfs 控制。
  - 新增 UCI 配置，例如：
    ```
    config usb 'usb'
        option mode 'auto'   # auto | usb2 | usb3
    ```
  - 新增 `/etc/init.d/usb-speed`（或 hotplug 脚本）：
    - `usb2`：禁用 USB3 根 hub（历史草案；实测不可行，最终用端口 `disable`）。
    - `usb3`：恢复默认。
    - `auto`：不干预。
  - LuCI：在“系统 → 系统”或新增“系统 → USB”页，提供三选一 + 说明。
- **备选：构建期选项**
  - 若运行时切换不稳定，则在 DTS 中固定 `maximum-speed = "high-speed"`（强制 2.0）作为一个独立构建变体。

### 2026-12-07 已实现

- 实际可用入口是 xHCI 的 USB3 端口控制：`/sys/bus/usb/devices/usb2/2-0:1.0/usb2-port1/disable`。
  - `usb2`：写 `1`，设备从 USB3 断开并在 USB2 总线上以 480 Mbps 重新枚举。
  - `usb3`：写 `0`，必要时 unbind/rebind `xhci-mtk`，设备恢复 5000 Mbps。
  - 仅关闭 USB3 根 hub 的 `authorized` 不会让设备回落到 USB2，不能作为实现。
- 新增 `/usr/bin/usb-mode`、`/etc/init.d/usb-mode`、`/etc/config/usb_mode` 和 LuCI `系统 → USB 速率`，默认 `usb3`。
- 切换前停止 aria2/Samba、`sync`、卸载 `/mnt/sd`；切换后 `block mount` 回挂并恢复服务；已挂载且无法卸载时拒绝切换。
- 真机验证：`5000 → 480 → 5000` 可逆，`/mnt/sd` 自动回挂，aria2/Samba running；默认 usb3 启动不会无谓卸盘。

### 验收标准

1. 三种模式可在 LuCI 切换并持久化。
2. 切换为 `usb2` 后，`/sys/bus/usb/devices/2-1/speed` 为 `480`（或设备枚举到 USB2 总线），存储可正常挂载读写。
3. 切换为 `usb3` 后恢复 `5000`。
4. 连续 1 小时无 `device offline error` 增长（在 usb2 模式下）。
5. `auto` 模式不改变现有行为。

### 风险 / 注意

- 实测仅关闭 USB3 根 hub 的 `authorized` 不会回落；必须使用 xHCI 端口 `disable` 属性。
- 禁用 USB3 会影响同一控制器上的其他 USB3 设备。
- SD 读卡器掉线的根因也可能是供电/线材/接触，软件降速只是缓解；文档中应同时建议更换带供电 HUB 或 USB2 线。

---

## B-002 IPTV 只提供 M3U（Xtream 已取消，2026-12-05）

- **决策**：IPTV 只提供 M3U，不再恢复/重写 Xtream API；`iptv-xtream.py` / 8080 不需要。
- **现有 M3U 链路**：`/etc/iptv-channels.txt` → `channel_sync.py`（每日 04:30）→ `new_channels.txt` → `udpxy <udpxy-port>`；客户端使用 M3U 地址。
- **历史**：曾缺 `/usr/bin/iptv-xtream.py`；备份中只有 `10_disable_services` 引用 `iptvxtream`，无源码，已不再需要。

## B-003 恢复 IPTV 热插拔与路由修复脚本（待源码）

- 缺 `/usr/bin/ts-route-fix`、`/etc/hotplug.d/iface/99-iptv`、`/etc/hotplug.d/iface/99-ts-route`。
- 当前由 `iptvguard.sh`（每 2 分钟）兜底 IPTV；Tailscale 正常，暂不影响。
- 2026-12-05：IPTV 只保留 M3U，Xtream 取消；这些 hotplug / `ts-route-fix` 对当前 M3U 非必需，`iptvguard` 兜底即可。

---

## B-004 mwan3 双拨启动可靠性（历史项，已被单 WAN 决策取代）

> 2026-12-05 起固件只保留单 WAN（见 B-014 与下方单 WAN 决策项），mwan3/wanb 不再集成。以下内容仅为 v1.0.1 时期历史记录，不要在新固件上复现；`mwan3-pre` 相关文件已从固件覆盖层删除。

- **登记日期**：2026-12-04
- **背景**：v1.0.1 上启用 mwan3 3.6.12 时报 `unknown and tracking is down (31)`，表 1/3 为空；`mwan3rtmon` 日志 `cannot open nft batch file`，服务停在 inactive。
- **根因**：mwan3 的 `restart`（stop+start）存在竞态，`mwan3rtmon` 在 `table inet mwan3`/`mwan3_custom_v4` 尚未建立时启动并退出，导致整个服务 inactive。mwan3 代码与旧 APK 完全一致，内核加路由/nft skeleton 本身都正常。
- **已验证**：手动 `nft -f /lib/mwan3/mwan3-skeleton.nft` 后 `mwan3 start` → wan/wanb 双 online、表 1/3 有默认路由、141 条 nft 链；随后启动 OpenClash，7890 正常、两套 ip rule 并存，**可共存**。
- **修复（已进仓库）**：
  - `wrt_core/files/S20P-WIFI-YES/etc/init.d/mwan3-pre`（START=98）：mwan3 启动前预加载 nft skeleton。
  - `etc/uci-defaults/89-mwan3-pre-enable`：开机启用该 pre 服务。
  - `target_fixes.sh`：给 mwan3 init 追加幂等 `restart()`（stop → 重载 skeleton → start）。
- **验收**：重启后 `mwan3 status` 双 online、表 1/3 有默认路由、OpenClash 7890 正常。
- **真机 A 已应用并验证（2026-12-04）**：安装 mwan3-pre、追加 restart 补丁、启用 mwan3；重启后 `wan/wanb online`、`table1/3 default=1`、`nft=141`、`balanced wan 50%/wanb 50%`、OpenClash 7890、baidu 200、DNS 正常。
- **关联风险**：见 B-005。

---

## B-005 Tailscale table 52 被清空导致 TCP 断连（真机已加守护，下次构建内置）

- **登记日期**：2026-12-04
- **现象**：`tailscale status` 显示节点 active、`tailscale ping` 有 pong，但宿主机 `ssh TAILSCALE_ROUTER_IP`、TCP 22/<http-port> 全部超时；路由器侧 `ip route show table 52` 为空，而 `tailscale0` 仍有 `TAILSCALE_ROUTER_IP/32`。
- **根因**：
  - Tailscale 在 Linux 上把 `100.64.0.0/10`（以及 accept-routes 的子网）放在 **table 52**，主表没有该网段路由；`ip rule 900 to 100.64.0.0/10 lookup 52` 由 tailscaled 自己添加，不是 OpenClash。
  - `/etc/init.d/tailscale` 的 `start_service()` 无条件执行 `/usr/sbin/tailscaled --cleanup`。在守护进程已运行时调用 `start`（脚本/服务重载、手工操作）会清掉 tailscale0 地址、table 52 路由和 nft 规则；procd 又不会启动第二个实例，于是 **status/ping 仍正常（用户态 + disco 直连），但回给对端的 TCP 包无路由**。
  - 本次在 `tailscale set --accept-dns=false` 后首次出现，随后 OpenClash/mwan3 的规则重建期间再次复现。
- **为什么不是 OpenClash 冲突**：OpenClash 用的是 `fwmark 0x162 -> table 354`，并把 `100.64.0.0/10` 放进 `PROXY_THROW_NETS` / localnetwork 列表（不代理）；两套规则可以并存。真正的问题是 table 52 在运行期被清空。
- **处理（真机已做，仓库已带）**：
  - 修 `start_service()`：仅当 `pidof tailscaled` 不存在时才执行 `--cleanup`，**保留** `procd_open_instance`，避免 `start` 把实例删掉。
  - 新增 `/usr/sbin/tailscale-route-guard` + `/etc/init.d/tailscale-route-guard`（每 30s 检查，缺失则补 `100.64.0.0/10 dev tailscale0 table 52` 和 rule 900）。
  - 新增 `/etc/hotplug.d/iface/90-tailscale-route-guard`（tailscale0 ifup 时立即修一次）。
  - `etc/uci-defaults/89-tailscale-route-guard-enable` 开机启用守护。
- **验收**：`ip route get TAILSCALE_HOST_IP` 走 `dev tailscale0 table 52`；netns 测试中删除 rule+route 后 `--once` 能恢复；`tailscale status` 正常、SSH 可达。
- **注意**：守护只补 `100.64.0.0/10`。accept-routes 的子网路由（如 10.0.1.0/24、HOST_LAN_IP/24）若一并丢失，需要 `tailscale restart` 才能完整恢复。
- **事故记录**：第一版补丁在 `start_service()` 里直接 `return 0`，procd 收到空实例列表后停掉了 tailscaled，导致真机 Tailscale 离线。已改为“只跳过 cleanup、保留实例声明”；真机恢复用 reboot 或替换 init 后 `restart`。
- **真机恢复与验证（2026-12-04 13:45）**：替换 init 后首次 `start` 由 procd 干净重启一次（PID 1786→5011），随后再次 `start` PID 保持 5011，确认幂等；`ip route get TAILSCALE_HOST_IP` 走 table 52、`tailscale ping` pong、SSH 正常；mwan3 wan/wanb 双 online、表 1/3 有默认路由、OpenClash 7890、baidu 200、DNS 4。
- **附带修复**：真机上 `ttyd.@ttyd[0].enable` 为 0，已置 1 并重启，<ttyd-port> 监听 `LAN_ROUTER_IP`（仓库默认仍为 disabled，见 `91-ttyd-enable`）。

---

## B-006 ttyd 网页终端空白（WebGL 渲染器失败）

- **登记日期**：2026-12-04
- **现象**：LuCI 的“终端”页面或 `http://LAN_ROUTER_IP:<ttyd-port>` 空白，但 ttyd 进程在、<ttyd-port> 在监听、WebSocket 握手 101，服务端日志/抓包已发送 `0ImmortalWrt login: `。
- **根因**：ttyd 1.7.7 前端默认 `rendererType: "webgl"`。WebGL 不可用、被浏览器禁用或驱动异常时，xterm 的 WebGL renderer 不创建 `.xterm-rows`，画面空白；PTY 数据其实已到达客户端。
- **定位方法**：Chrome CDP 对比 `?rendererType=webgl|canvas|dom`：
  - webgl/canvas：`.xterm-rows` 不存在，空白
  - dom：`.xterm-rows` 出现 `ImmortalWrt login:`，截图正常
- **修复（真机已做）**：
  - `uci add_list ttyd.@ttyd[0].client_option='rendererType=dom'` + `uci commit ttyd` + `/etc/init.d/ttyd restart`
  - 仓库 `91-ttyd-enable` 也会写入该选项（仍保持 ttyd 默认 disabled 的安全策略）。
- **验收**：`http://LAN_ROUTER_IP:<ttyd-port>` 出现 `ImmortalWrt login:`，可登录执行命令；浏览器需强制刷新一次以丢弃旧页面。

---

## B-007 DDNS 更新持续失败（2026-12-04 巡检）

- `myddns_ipv4`（<ddns-provider-a>.org）和 `myddns_<ddns-provider-b>_v4` / `myddns_ipv6`（<ddns-provider-b>.com）每 10 分钟报 `Updating IP at DDNS provider failed`。
- 本机 `/etc/ddns/get_v4.sh` 返回 `WAN_IPV4`，`get_v6.sh` 返回 `WAN_IPV6`，IP 获取正常；问题在 provider 凭据/更新 URL/域名状态。
- 2026-12-04 17:xx 复核：`/var/log/ddns` 显示更新其实成功（<ddns-provider-a> 返回 `good WAN_IPV4`，<ddns-provider-b> 返回 `addresses updated`）；warning 来自双 WAN/重拨后本地 DNS 仍返回旧 IP。当前 `nslookup` 公私网都已回到 `WAN_IPV4`。
- 2026-12-07 决定：`ddns-scripts` 升级到 **2.8.7**（本地覆盖包 `wrt_core/packages/ddns-scripts`，构建时替换 feed）；`/etc/ddns/get_v4.sh`、`get_v6.sh` 保留为**手动可选脚本源**，默认 `ip_source=network`（`wan`/`wan6`）不变。说明见 `docs/DDNS.md`。
- warning 处理：provider 本身不需要改；重拨后本地 DNS 仍旧属环境现象，可延长 check/force interval，非阻塞。

## B-008 igmpproxy 崩溃循环

- 配置 upstream 是 `network wan`、`altnet 192.168.1.0/24`，但 IPTV 源在 `pppoe-iptv`（IPTV_WAN_IP）。
- 日志 `No interfaces found for source IPTV_WAN_IP`，procd `crash loop 6 crashes`。
- 2026-12-04 17:xx 真机已修：upstream `iptv`、zone `iptv`，初始 altnet `OPERATOR_IPTV_CIDR`；igmpproxy running，配置为 `phyint pppoe-iptv upstream`，udpxy 200。
- 2026-12-05 随访：IPTV 组播源实际为 `OPERATOR_IPTV_IP`，日志报 `source address ... not in any valid net`；真机 altnet 增加 `OPERATOR_IPTV_CIDR`，重启后运行正常。
- **2026-12-07 复发**：10:44 出现 `procd: Instance igmpproxy::instance1 in a crash loop 6 crashes`；手动启动后稳定。根因是 init 里的 `procd_add_interface_trigger "interface.*" ... reload`：IPTV 接口事件会反复 stop/start，旧实例尚未释放 MC-Router API，新实例报 `Address in use`，procd 6 次后判定 crash loop。
- **修复**：移除 init 的逐接口 reload 触发器；`/etc/hotplug.d/iface/95-igmpproxy` 改为 ifup 时仅在未运行时 start、ifdown 时 stop；`procd_set_param respawn 3600 5 0`。真机验证：重复 ifup 不重启（PID 不变），ifdown 停止，ifup 重新启动；当前 running。
- 下一版：用 `etc/uci-defaults/92-igmpproxy-upstream` 固化 altnet，并带入新的 init/hotplug 覆盖文件。

## B-009 taskplan 初始化脚本 status 缺失

- `/etc/init.d/taskplan` 有 `start()`/`boot()`，没有 `status()`；`/etc/init.d/taskplan status` 输出 `Syntax: ...`。
- `taskplan.@global[0].enabled='0'`，当前任务未启用。
- 2026-12-04 17:xx 真机已补 `status()`，但 `rc.common` 对非 procd 脚本仍打印 usage；taskplan global 仍 disabled，功能未启用。
- 2026-12-07：已加 `EXTRA_COMMANDS="status"` + `EXTRA_HELP`，`/etc/init.d/taskplan status` 可正常返回；下一版内置。

## B-010 smartdns / hd-idle 未启用

- `smartdns.@smartdns[0].enabled='0'`，`hd-idle.@hd-idle[0].enabled='0'`；两者都是 `active with no instances`。
- 当前 DNS 走 dnsmasq + OpenClash（<clash-dns-port>）；`sda` 是 SD 读卡器，不建议对它做 hd-idle 休眠。
- 下一版：决定启用/配置还是从镜像移除，避免“装了但没跑”。

## B-011 挂载路径与文档不一致

- fstab 把 UUID `d790d11f...` 挂到 `/mnt/sd`，`/mnt/usb` 只是空目录；Aria2 用 `/opt/share/Aria2`，Samba 共享 `/opt/share`，均未引用 `/mnt/usb`。
- 当前功能正常，但旧文档/脚本仍写 `/mnt/usb`，易误判。
- 下一版：统一为 `/mnt/sd` 或把 fstab target 改回 `/mnt/usb`，并同步 Aria2/Samba/文档。

## B-012 每日自动重启 03:12 / cron 审计

- `autoreboot` 每天 03:12 执行 `reboot`；cron 还有 netguard/iptvguard/iptvcheck/epg_update/channel_sync/drop_caches/OpenClash geo。
- 下一版：确认每日重启是否必要；如保留，写入文档；如不必要，关闭 autoreboot。

## B-013 Tailscale accept_routes / MagicDNS 复核

- `tailscale.settings.accept_routes='1'`、`RouteAll: true`、`dns_mode='magicdns'`；当前 table 52 只有 `100.64.0.0/10`，未发现冲突。
- 下一版：确认是否需要接受 peer 子网路由；若不需要，设 `accept_routes=0`，避免与 LAN/mwan3 路由冲突。

## B-014 mwan3 负载均衡默认规则（已撤销，2026-12-05）

- 真机曾启用 `mwan3.default_rule_v4.enabled=1`、`sticky=0`、`balanced`；出站 50/50 验证通过，Tailscale 未 pin（B 方案）。
- **2026-12-05 决策**：多拨/多 WAN 全部撤销，只保留单 WAN；mwan3 包/服务/默认规则不再集成，默认规则不再固化。
- **例外**：未来从 USB 接移动 PoE（4G/5G 模块）时再单独评估。

---

## B-015 nlbwmon 客户端流量不显示（2026-12-05 二次修复）

- **2026-12-04 初次处理**：`commit_interval` 从 `24h` 改为 `1m`，设置绝对周期 `2026-12-01/30`，尝试改名旧库；当时 `periods/download` 能返回数据。
- **2026-12-05 复发**：LuCI「带宽监控」再次空白；`/usr/libexec/nlbwmon-action periods` 返回 `{ "periods": [ ] }`。
- **根因 1（启动时区）**：`nlbwmon` 可能先于 `/tmp/TZ` / `/etc/TZ` 就绪启动，`localtime` 回退 UTC，按 `2026-12-01/30` 算出 `20261201`，去加载 `20261201.db.gz`；实际数据库是 `20261130.db.gz`。`nlbw -c list` 在第一个缺失周期就停止，所以 `periods` 为空。
- **根因 2（残留实例）**：排查时执行的 `nlbwmon -h` 在此版本不会只打印帮助，而是继续以默认配置启动实例；多个实例反复重建 `/var/run/nlbwmon.sock`，客户端可能连到没有数据的实例。已全部清理，只保留 procd 管理的一个。
- **根因 3（前端依赖）**：LuCI 页面调用的是 `/usr/libexec/nlbwmon-action`（`fs.exec_direct`），不是 ubus；`nlbwmon` 二进制没有 ubus 字符串与该页面无关。
- **真机修复**：
  - `/etc/init.d/nlbwmon` 在 `procd_set_param command` 前显式传入 `TZ=$(uci -q get system.@system[0].timezone)`（当前 `CST-8`），不再依赖 `/tmp/TZ` 的创建顺序。
  - `/usr/libexec/nlbwmon-action` 的 `periods` 加 `sort -u`，去掉同一周期的重复项。
  - 停止服务、清理所有 `nlbwmon` 进程和旧 socket 后重启；确认只有一个实例，`/proc/pid/environ` 中有 `TZ=CST-8`。
- **验证**：`periods` 返回 `["2026-11-30"]`；`download -t 2026-11-30` 返回客户端流量；页面刷新后应能显示。
- **说明**：周期标签当前是 `2026-11-30` 而不是 `2026-12-01`，是 `nlbwmon` 绝对周期按 UTC 对齐加本地时区造成的；数据仍是当前周期，文件与周期已一致。彻底消除这一天偏差需要修 `nlbwmon` 的 `timing.c`（改为本地午夜对齐）。
- **2026-12-07 再次复现**：10:30 重启后 `/var` tmpfs 被清空，nlbwmon 又被 WAN ifup 重启了几次，页面在 10:33 仍为空；10:35 首次提交后恢复。说明只靠 tmpfs + 1m 提交无法保证重启后立即可用。
- **真机存储迁移**：`nlbw -c commit` 后把 `/var/lib/nlbwmon/.` 复制到 `/opt/share/nlbwmon/`，UCI 改为 `database_directory=/opt/share/nlbwmon`、`commit_interval=10m`；重启 nlbwmon 后 `periods` 和 `download` 正常，数据库在 `/opt`，重启后可直接加载历史。
- **下一版**：用 `wrt_core/files/S20P-WIFI-YES/etc/init.d/nlbwmon` 与 `.../usr/libexec/nlbwmon-action` 覆盖固化；`etc/uci-defaults/94-nlbwmon-defaults` 创建 `/opt/share/nlbwmon` 并固化 `database_directory=/opt/share/nlbwmon`、`commit_interval=10m`、`database_interval=2026-12-01/30`。

## B-016 备份/恢复验证（2026-12-04）

- 新备份：`/opt/share/s20p-backup/sysupgrade-final-20261204-175242.tar.gz`（25.5MB，SHA256 `32971ab8...`），宿主机副本 `/home/HOST_USER/s20p-backups/`。
- 沙箱恢复：解包 148 个文件，`uci -c` 解析 0 错误；包含 `/etc/config`、`/etc/ddns`、`/etc/iptv-channels.txt`、`/etc/hotplug.d/iface`。
- `s20p-backup` 的 `factory.bin` / `gpt-backup.bin` / `etc-config.tar.gz` 校验 OK；`factory`/`gpt` 属于刷机级恢复，未做破坏性测试。
- 不含 `/usr/bin/iptv-xtream.py`、`ts-route-fix`（系统上已缺失）；OpenClash 配置另有 `openclash.tar.gz`。

---

## B-017 多拨 / 多 WAN 方案撤销（2026-12-05）

- **决策**：目前不使用双 PPPoE、多 WAN；只保留单 WAN。mwan3 包/服务/默认规则移除；wanb、macvlan、firewall 中的 wanb 引用清理。
- **实测依据**：
  - A 单独 16 连接：~708 Mbps 下行；4 连接：~116 Mbps 上行。
  - B 单独 16 连接：~528 Mbps 下行；4 连接：~122 Mbps 上行。
  - A+B 同时 60 秒并发（华为 / 南大等国内镜像，HTTP/HTTPS 都试过）：合计始终 ~0.8–0.95 Gbps，未翻倍，接近 1G 总上限。
  - 结论：两条 PPPoE 共享约 1G 总带宽（或存在本机/ONT 瓶颈），多拨没有 2x 收益；复杂度和 Tailscale/OpenClash 干扰不值得。
- **例外**：未来从 USB 接移动 PoE（4G/5G 模块）属于另一种场景，再单独评估 USB WAN / mwan3。
- **仓库变更**：
  - deconfig 移除 `CONFIG_PACKAGE_mwan3` / `CONFIG_PACKAGE_luci-app-mwan3`。
  - 删除 `mwan3-pre`、`89-mwan3-pre-enable`、`99-wanb-mwan3-route`。
  - `update.sh` 不再更新 mwan3 源。
  - 保留 `target_fixes.sh` 的 mwan3 补丁作为未来 USB PoE 备用（不构建 mwan3 时无影响）。
- **真机**：已确认单 WAN，`pppoe-wan` <wan-ipv4>，只有一条默认路由；mwan3 包/规则/表均无；备份 `/root/singlewan-20261205-152522`。

---

## B-018 Aria2 init 不自动创建下载目录（2026-12-05 真机已修，下一版内置）

- **现象**：UCI `aria2.main.dir=/mnt/sd/Aria2` 但目录不存在；`/etc/init.d/aria2` 先执行 `[ -d "$dir" ]`，不存在就直接报 `Please create download dir first.` 退出，后面的 `_make_dir "$dir"` 永远执行不到。LuCI 只显示“Aria2 - 运行状态”，看不到错误。
- **真机修复**：创建 `/mnt/sd/Aria2`，`chown aria2:aria2`、`chmod 775`；同步 UCI 与 `aria2.conf.main` 的 `dir`；服务 running，RPC <aria2-rpc-port> 正常，测试下载成功。
- **下一版**：用 `wrt_core/files/S20P-WIFI-YES/etc/init.d/aria2` 覆盖包内 init，在检查前创建目录；`/mnt/*` 先确认父挂载存在，避免在 overlay 上误建；创建后 `chown "${user:-root}"`、`chmod 775`。

---

## B-019 taskplan start 的 arithmetic syntax error（2026-12-05 已修）

- **现象**：`/etc/init.d/taskplan start` 打印 `/etc/rc.common: line 73: arithmetic syntax error`，返回码仍为 0；原始备份也能复现。
- **定位**：`rc.common:73` 只是 `extra_command` 里的 `local cmd`，不是算术语句。实际是 taskplan 内 `lsum=$(uci -q show taskplan | grep -c "ltime\[[0-9]\]" || echo 0)` 在 0 匹配时，`grep -c` 输出 `0` 且退出码 1，`|| echo 0` 又追加一个 `0`，得到 `"0\n0"`；后面 `$((lsum-1))` 触发 arithmetic syntax error。`ssum` 同理。
- **修复**：把这两处 `|| echo 0` 改为 `|| true`；真机已修，并加文件覆盖 `wrt_core/files/S20P-WIFI-YES/etc/init.d/taskplan`。
- **结果**：`lsum=0`、`$((lsum-1))=-1` 不再报错；无功能影响，返回码仍 0。

---

## B-020 QuickStart 设备管控与 quickstart-netpolicy（2026-12-07）

- **QuickStart 是什么**：iStoreOS 的首页/设备管理后端，包名 `quickstart`（当前 0.18.0），LuCI 前端 `luci-app-quickstart`。设备列表、静态 IP、首页卡片、设备“停用网络”等都由它管理。
- **电视断网怎么实现**：不是关 WiFi/DHCP，而是按 MAC 在防火墙 forward 链拦截。当前电视 `AA:BB:CC:DD:EE:FF` 同时存在：
  - `/etc/config/quickstart-access.nft`：`iifname "br-lan" ether saddr ... jump reject_to_wan comment "QuickStart pause ..."`，由 firewall 的 `quickstart_access_prepend` include 插到 forward 链前部。
  - `/etc/config/firewall`：`quickstart_block_e8517704d432`，`src_mac ... dest wan REJECT`，带 `quickstart_access_version=1`。
  - 当前任务日志最新一条为 `verify/committed`（2026-12-07T02:37Z），所以电视断网是实际生效的。
- **为什么不稳定**：
  - `2026-12-07T02:23Z ~ 02:30Z` 的 5 次 restrictions 任务都是 `recover/recovery_required`，时间正好在 10:30 重启前后；任务被重启打断，需要恢复快照。
  - `quickstart-netpolicy` 未安装；它是 QuickStart 新版设备策略/限速/配额的独立 eBPF/TC 引擎，缺失时 v2 策略层会报 `netpolicy_unavailable` / `recovery_required`，简单“停用网络”仍可回退到 nft 规则。
- **quickstart-netpolicy 是什么**：`kenzok8/small-package` 里的独立包（0.2.1-rc20261113，aarch64），提供 `/usr/bin/quickstart-netpolicy`、init 和 `/etc/config/quickstart-netpolicy`；默认 `main.enabled=0`。不是 `quickstart` 的依赖，当前构建没有选中它，所以 `apk add quickstart-netpolicy` 找不到包。
- **验证**：上游 aarch64 tarball SHA256 `ef2dd2...` 与 Makefile 一致；在真机用 lo 测试二进制可启动并加载 eBPF/TC（`--enable-traffic`），内核无 BTF 也能运行（自带 BTF）。
- **构建处理**：`custom_feed.sh` 的包列表加入 `quickstart-netpolicy`，`istore.config` / `compile_base.config` 增加 `CONFIG_PACKAGE_quickstart-netpolicy=y`。保持默认 `enabled=0`，由 QuickStart 在需要 v2 策略时启动；简单“停用网络”继续走 nft 规则。
- **待办**：下一版刷机后验证 QuickStart 的限速/设备策略页面；若仍报 recovery，再检查 netpolicy 是否被 QuickStart 自动 enable，以及是否需要清掉重复的 legacy `BL_` 防火墙规则。
- **详细设计**：见 `docs/LAN_CONTROL.md`。

---

## B-021 上游选择：不切官方 LTS/stable（2026-12-07）

- 官方 `openwrt/openwrt` master 与 `immortalwrt/immortalwrt` master 均无 S20P 设备支持（`02_network` 无 `s20p`，DTS 无对应设备）；24.10 已在 2026-09 后 EOL，25.12 官方稳定版也没有 S20P。
- 当前 `VIKINGYFY/immortalwrt@owrt` 支持 `supergateway,s20p`，但它是多平台自用分支、内核 6.18、跟随 HEAD，不是 S20P 专项 release。
- S20P 专项社区方案：`chasey-dev/immortalwrt-mt798x-rebase@25.12`（`clx,s20p`，内核 6.12），`LucxXxifer/clx-s20p-firmware` 基于它做固定上游和 U-Boot GPT 修复；切换属于换基座，需要完整备份/U-Boot 救援和硬件验收。
- **决策**：短期不切树；先固定当前已验证的上游 commit、冻结功能、按发布节奏升级。中期如做 v2，再单独评估 chasey-dev 25.12 / clx-s20p 方案。详见 `docs/UPSTREAM.md`。
- **2026-12-07 已落地**：`COMMIT_HASH=28009224876232b35ce495aca19c4cc61f50072c`、`EXPECTED_KERNEL=6.18`；`pre_clone_action.sh` 和 `repo.sh` 改为 fetch+checkout，构建日志/`repo_flag` 使用实际 HEAD。

## B-022 Tailscale 节点与实时流量（2026-12-07）

- QuickStart 只面向 LAN（`br-lan`），没有 `tailscale0` 采样器；`network.tailscale` 被识别但显示“流量采样暂不可用”是能力边界，不是 Tailscale 故障。
- 现有 `luci-app-tailscale-community` 已显示节点、在线状态、直连/中继和累计 RX/TX；新增只读页面 `VPN → Tailscale 流量`，复用 `ubus tailscale get_status`，每 3 秒按累计值差值显示实时速率。
- 文件：`www/luci-static/resources/view/tailscale-traffic.js`、`usr/share/luci/menu.d/luci-app-tailscale-traffic.json`；另加 QuickStart 首页磁贴 `usr/share/quickstart/cards.d/tailscale.json`、`www/luci-static/tailscale/quickstart/card.b31d7e60.js`、`usr/lib/lua/luci/controller/tailscale_card.lua`（数据接口 `/cgi-bin/luci/admin/services/tailscale/card/summary`）。
- 实测 nlbwmon 添加 `100.64.0.0/10` 也看不到本机 Tailscale 流量（TUN/本地输出不经 forward），已回退，不使用 nlbwmon 统计 Tailscale。详见 `docs/TAILSCALE_TRAFFIC.md`。

---

## B-023 网络可达性磁贴（2026-12-07）

- QuickStart 首页第二个自定义磁贴 `plugin.reachability`，展示 10 个代表性站点：百度、腾讯、阿里云、微软、苹果、谷歌、维基百科、GitHub、OpenAI、YouTube。
- 探测脚本 `/usr/bin/reachability-check` 并行 curl，结果缓存 `/tmp/reachability.json`；Lua 接口 `/cgi-bin/luci/admin/services/reachability/card/summary` 在缓存超过设定间隔（默认 5 分钟）时后台刷新；支持手动刷新和自由填写自动间隔（0～10080 分钟，0 = 关闭自动刷新）。
- 状态：2xx/3xx 可达（绿）、4xx/5xx 受限（黄）、000/超时不可达（红）；OpenAI 常见 421 显示受限。
- 文件：`www/luci-static/reachability/quickstart/card.2b7d9e64.js`、`usr/share/quickstart/cards.d/reachability.json`、`usr/lib/lua/luci/controller/reachability_card.lua`、`usr/bin/reachability-check`。
- 支持磁贴内“编辑站点”：最多 20 个，保存到 `/etc/config/reachability`，可恢复默认；URL 限 http(s)。右上角“刷新”可立即探测；自动间隔可自由填写 0～10080 分钟，0 表示关闭。
- 详见 `docs/REACHABILITY.md`。

---

## B-024 WAN 暴露面复核（2026-12-07）

- **2026-12-09 更新**：FastNet `<fastnet-backend-port>/tcp` 已关闭，新增公网 LuCI `<https-luci-port>/tcp`；当前保留入站为 `<frp-port>/tcp`、`<frp-tunnel-port>/tcp`、`<aria2-port>-<aria2-port-end>/tcp+udp`、`<frp-p2p-port>/udp`、`<tailscale-port>/udp`、`<ipsec-port>/udp`、`<https-luci-port>/tcp`。以下为 2026-12-07 历史记录。
- 当前 WAN 允许的入站端口：
  - `<frp-port>/tcp` FRP
  - `<frp-tunnel-port>/tcp` FRP 隧道
  - `8897/tcp` linkease
  - `<fastnet-backend-port>/tcp` fastnet
  - `<aria2-port>-<aria2-port-end>/tcp+udp` aria2/BT
  - `<frp-p2p-port>/udp` FRP P2P
  - `<tailscale-port>/udp` Tailscale
  - `<ipsec-port>/udp` IPSec
- FRP、Tailscale、IPSec 属于明确需要；`<fastnet-backend-port>/tcp` FastNet 外网测速和 `<aria2-port>-<aria2-port-end>/tcp+udp` aria2/BT 经确认需要保留。
- **2026-12-07 决定**：`8897/tcp` LinkEase/易有云不使用，已关闭：
  - `linkease_app_entry.main.enabled=0`，服务 stop + disable，进程和 `19290` 监听均消失。
  - `firewall.linkease.enabled=0`，`fw4` reload 后 WAN 链不再有 `dport 8897`。
  - 新增 `etc/uci-defaults/96-disable-linkease`，下一版首次启动自动执行；保留包本身，避免 iStore 依赖问题。
- 当前 WAN 入站保留：`<frp-port>/tcp`、`<frp-tunnel-port>/tcp`、`<fastnet-backend-port>/tcp`、`<aria2-port>-<aria2-port-end>/tcp+udp`、`<frp-p2p-port>/udp`、`<tailscale-port>/udp`、`<ipsec-port>/udp`（ISAKMP 在 `accept_to_lan` 链，仍生效）。
- `8767`（ysp-live）、`<aria2-rpc-port>/6972`（aria2 RPC/BT）、`<ttyd-port>`（ttyd）、`7890`（OpenClash）、`22/<http-port>` 当前没有 WAN 放行，保持。

---

## B-025 igmpproxy 保活策略（2026-12-07 真机已修，下一版内置）

- **根因**：`/etc/init.d/igmpproxy` 原来对每个 `interface.*` 事件执行 `reload`。IPTV 接口抖动时旧实例还没释放 MC-Router API，新实例报 `MC-Router API already in use`，procd 连续 6 次后判定 crash loop 并放弃。
- **策略**（三层，不再逐事件 reload）：
  1. **procd respawn**：`procd_set_param respawn 3600 5 0`，崩溃后无限重试，不会 5 次后放弃。
  2. **iface hotplug**：`/etc/hotplug.d/iface/95-igmpproxy`
     - `iptv ifup`：仅当没有进程时 `start`，重复 ifup 不重启已有实例。
     - `iptv ifdown`：`stop`，并等待旧进程退出（最多 5 秒），降低紧接着 ifup 的 API 竞态。
  3. **低频守护**：`/usr/bin/igmpproxy-guard` + `/etc/init.d/igmpproxy-guard`，每 30 秒检查一次，使用 `flock` 串行化：
     - IPTV down：停止 igmpproxy。
     - 无进程：启动。
     - 多实例：串行 stop → 等待 → 必要时 TERM/KILL → start 一个。
     - 配置缺失、配置不含当前 `l3_device`、配置比进程新、进程比 IPTV 接口老：串行 restart。
     - 90 秒冷却，避免配置真的坏掉时每分钟反复重启；5 秒时间容差避免秒级 mtime 误差导致误重启。
- **真机验证**：
  - 重复 ifup：PID 不变。
  - ifdown：进程停止；再次 ifup：正常启动。
  - 手动 stop 后 guard 自动 start；连续运行不重复重启。
  - 模拟“配置比进程新”：guard 重启一次，之后稳定，无 churn。
  - 通过 udpxy 拉流 CCTV-1（`239.109.205.118:8880`）6 秒收到 6.1MB，HTTP 200，组播链路正常。
  - 当前 `igmpproxy` 和 `igmpproxy-guard` 均 running，无新的 crash loop。
- **文件**：`etc/init.d/igmpproxy`、`etc/hotplug.d/iface/95-igmpproxy`、`usr/bin/igmpproxy-guard`、`etc/init.d/igmpproxy-guard`、`etc/uci-defaults/95-igmpproxy-guard-enable`。
- **仍存边界**：如果 netifd 漏发 ifdown 且接口以同名设备重建，guard 依靠 `l3_device`/接口 uptime/配置 mtime 在 60 秒内修复；极端密集的 ifdown/ifup 仍可能短暂竞态，但不会再形成 6 次 crash loop。


---

## B-026 真机配置备份（2026-12-07）

- 新备份：`/opt/share/s20p-backup/sysupgrade-final-20261207-154626.tar.gz`（25.5M，`tar -tzf` 校验通过）。
- SHA256：`fe4e560fc4eda9ebdc7c20e06c71603f9dbfd97fdf7fb6008140bf5cb6545e0e`。
- 覆盖本次变更后的 `/etc/config`（含 LinkEase 关闭、igmpproxy/guard、QuickStart 卡片、nlbwmon、reachability 等）；固件文件本体仍在 `wrt_core/files/S20P-WIFI-YES`，随下一版构建进入镜像。
- **2026-12-07 USB 备份**：`/mnt/sd/s20p-backup-20261207/`，含 `pre-migration/`、`post-migration/`、openclash、docker、sysupgrade 和 `SHA256SUMS`；IPTV 模板/池子、notify.conf、ysp、nlbwmon 均已备份。

---

## B-027 统一通知通道修复与失败重试（2026-12-07 真机已验证）

- **现象**：`/mnt/sd/logs/notify.log` 有 `NOTIFY-FAIL webhook=000`，集中在 WAN 断线/重拨窗口；手动 `curl` webhook 返回 200，说明 URL 和 Mattermost 端正常。
- **根因**：`notify.sh` 只在 WAN 可用时才能推送；WAN 断线期间失败后直接丢弃，没有重试队列。
- **修复**：
  - `notify.sh --test [MESSAGE]`：绕过防抖，立即测试 webhook。
  - 失败通知写入 `notify-queue/`，`notify.sh --flush` 重试；cron 每 10 分钟执行一次。
  - 成功推送后顺带清空旧队列；队列上限 50 条。
  - JSON 转义、HTTP 状态记录、临时响应文件清理。
- **验证**：真机 `--test` 返回 HTTP 200；用无效 URL 模拟失败，消息进入队列，`--flush` 正确保留并记录 `still failing`；测试队列已清理。
- **文件**：`usr/bin/notify.sh`、`usr/share/luci/menu.d/luci-app-notify.json`、`usr/share/rpcd/acl.d/luci-app-notify.json`、`www/luci-static/resources/view/notify.js`、`etc/crontabs/root`、`etc/notify.conf.example`。

## B-028 frp 0.70.1 -> 0.71.1 配置迁移（旧 INI -> UCI/TOML）

- **登记日期**：2026-12-08
- **现状**：真机 frps 以 `/usr/bin/frps -c /var/etc/frps.ini` 运行，旧 INI：
  `bind_port=<frp-port>`、`bind_udp_port=<frp-p2p-port>`、`dashboard_port=<frps-dashboard-port>`、`dashboard_user/pwd`、`token`、`transport.tls.force=true`。
- **官方包**：`feeds/packages/net/frp` 0.71.1，init 生成 `/var/etc/frps.toml`，从 `/etc/config/frp` 的 `common` 段读取；`frps.uci-defaults` 只迁移 UCI 字段，不读 `/var/etc/frps.ini`。
- **风险**：直接切官方 feed 会丢 <frp-port>/<frp-p2p-port>/<frps-dashboard-port>/token 配置，frps 起不来。
- **任务**：
  1. 写迁移脚本，把 `/var/etc/frps.ini` 转成 `/etc/config/frp`（bind_addr/bind_port、bind_udp_port、quic_bind_port、admin_addr/port/user/pwd、token、tls_force）。
  2. 保留旧 INI 备份；迁移后检查 <frp-port>/<frp-p2p-port>/<frps-dashboard-port> 监听与 token。
  3. 确认 `luci-app-frps` 与 0.71.1 TOML 字段兼容。
  4. 真机验证通过后，再把 `frp` 从 custom_feed 移除。

---

## B-029 Tailscale 卡片本机节点重复（2026-12-09 已修复）

- **现象**：QuickStart Tailscale 卡片顶部 hero 已经显示“本机 ↓/↑”，底部节点列表又出现本机（旧版会再插入一个 `selfNode`，并且后端 peers 也可能包含本机）。
- **根因**：
  - 卡片在 `standard` 表单下额外 `selfNode` 拼接到 peer 列表前面；
  - `tailscale status --json` 的 `Self` 与 `Peer` 需要显式区分，消费端没有统一过滤本机；
  - 流量页表格也手工插入本机行，若 peers 含本机就会重复。
- **修复**：
  - `usr/share/rpcd/ucode/tailscale.uc`：`get_status` 增加 `self.id`，peers 循环跳过 `Self.ID`；
  - `usr/lib/lua/luci/controller/tailscale_card.lua`：按 `self.id` 和 `self.ipv4` 再过滤一次；
  - Tailscale 卡片：去掉 `selfNode`，底部只渲染远端 peer；本机流量保留在 hero；
  - `tailscale-traffic.js`：表格按本机 IP 过滤 peers，本机只保留手工插入的一行；
  - 卡片文件重命名 `card.a6e9a3fc.js` → `card.62b62f06.js`，`cards.d/tailscale.json` 版本 `2.2.1`。
- **验证**：
  - `ubus call tailscale get_status`：`self.id=ncY6...`，peers=7，peers 中无本机；
  - QuickStart 卡片：hero 显示本机，底部只显示 HOST_USER/peer-a/peer-b/peer-c/peer-d/peer-e/peer-f，无 ImmortalWrt；
  - 流量页：本机一行 + 远端 peer，无重复本机行。
- **文件**：`usr/share/rpcd/ucode/tailscale.uc`、`usr/lib/lua/luci/controller/tailscale_card.lua`、`www/luci-static/tailscale/quickstart/card.62b62f06.js`、`www/luci-static/resources/view/tailscale-traffic.js`、`usr/share/quickstart/cards.d/tailscale.json`。

---

## B-030 公网 LuCI：HTTPS + Basic Auth + fail2ban（2026-12-09 已实现）

- **目标**：公网只开 <https-luci-port>，LuCI 必须 HTTPS + Basic Auth + fail2ban；LAN/Tailscale/SSH 不受影响。
- **实现**：
  - `nginx-ssl` 监听 <https-luci-port>，反代 `127.0.0.1:<http-port>` uhttpd/LuCI；
  - <ddns-provider-b>：ACME DNS-01，Let's Encrypt RSA 证书（`YR2 ← Root YR ← ISRG Root X1`），自动续期；
  - f<ddns-provider-a>：家宽 <http-port>/<https-port> 被封、<ddns-provider-a> 无 CNAME/TXT/AAAA，使用 10 年自签证书；
  - Basic Auth 用户 `<basic-auth-user>`，密码在 `/root/luci-public-password.txt`；
  - fail2ban 两个 jail（Basic Auth 401、LuCI 登录 403），nftables 只 drop <https-luci-port>。
- **文件**：`docs/PUBLIC_LUCI_20261209.md`、`wrt_core/files/S20P-WIFI-YES/etc/nginx/**`、`etc/fail2ban/**`、`usr/bin/luci-public-cert`、`usr/bin/luci-f<ddns-provider-a>-cert`、`usr/bin/luci-public-passwd`、`etc/uci-defaults/95-luci-public`。
- **验证**：<ddns-provider-b> 证书链校验 0；f<ddns-provider-a> 自签 SAN 正确；两域名 401/200；LuCI 登录 302→200；fail2ban-regex 匹配；fw4 reload 后封禁保留。
- **限制**：DDNSTO 仍是另一条入口，不受本方案保护；如要求唯一入口需停用 DDNSTO。

---

## B-031 FastNet 预装 + <https-luci-port> 同源嵌入（2026-12-09 已实现/待构建）

- **现象**：LuCI 是 HTTPS <https-luci-port>，FastNet Web UI 是 HTTP <fastnet-backend-port>；首页测速卡片提示“当前 HTTPS 页面无法嵌入 HTTP 测速服务，请在新窗口打开 FastNet”。
- **修复**：
  - 不新增端口：nginx 在现有 <https-luci-port> 增加 `/webui/`、`/api/`、`/ping`、`/upload`、`/apps/fastnet/` 同源 location，反代到 `127.0.0.1:<fastnet-backend-port>`。
  - FastNet 改为 `127.0.0.1:<fastnet-backend-port>`，删除 WAN <fastnet-backend-port> 规则；已废弃的 8444 方案和文件移除。
  - `luci-app-fastnet` 控制器 `action_embed` 返回 `https://host:<https-luci-port>/webui/`。
  - QuickStart 卡片 chunk 接受 HTTPS，不再标记 mixedContent；卡片/chunk 加 `?v=fastnet-<https-luci-port>` 缓存刷新。
  - CBI “Open Web UI” 链接带 `proto=`。
  - FastNet 路径只允许 loopback、LAN、Tailscale/ULA；公网 <https-luci-port> LuCI 正常，但 FastNet 返回 403。
- **预装**：FastNet 0.8.10 二进制构建时从 KoolCenter 下载并 SHA256 校验；LuCI/Card/init/config/<https-luci-port> location 进 overlay；不启用 LinkEase 服务。
- **文件**：`docs/PUBLIC_LUCI_20261209.md`、`build.sh`（prepare_fastnet_binary）、`etc/nginx/conf.d/luci-common.locations`、`usr/lib/lua/luci/{controller/fastnet.lua,model/cbi/fastnet.lua,model/fastnet/card.lua,view/fastnet/status.htm}`、`usr/share/fastnet/**`、`www/luci-static/fastnet/**`、`etc/uci-defaults/{95-luci-public,96-fastnet-https-card,99-fastnet}`。
- **验证**：Tailscale 源访问 <https-luci-port> `/webui/`、`/api/nat` 均 200；公网源 LuCI 200、`/webui/` 403；8444/<fastnet-backend-port> 公网不可连；embed JSON 返回 <https-luci-port> 同源 URL；FastNet 仅 `127.0.0.1:<fastnet-backend-port>` 监听。
- **限制**：公网登录不提供测速；f<ddns-provider-a> 复用 <https-luci-port> 自签证书，首次需接受警告。

---

## B-032 Tailscale 直连防火墙 / Peer Relay 关闭（2026-12-09）

- 保留 **UDP <tailscale-port>** 直连；**UDP 41061 Peer Relay 已关闭**，WAN 规则和监听均已移除。
- `etc/uci-defaults/88-tailscale-firewall` 首次启动只确保 `Tailscale-Direct`，并清理旧 `Tailscale-Peer-Relay`/41061 规则。
- `etc/hotplug.d/iface/90-tailscale-route-guard` 在 tailscale0 启动时显式执行 `tailscale set --relay-server-port=""`，避免旧状态残留 41061 监听。
- `HOST_USER` 已在控制面板取消 `10.0.1.0/24` 通告；路由器路由表只剩 `HOST_LAN_IP/24`，无需额外路由过滤。
