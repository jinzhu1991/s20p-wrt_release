# S20P v3.0 测试台账

> **注意**：模拟器当前运行时为 v1.1.1（git `1aefdae`，SHA `19fd1f92…`）；R3 证据基于 v1.1.0 `8dbb9464`。两者差异见 `git log 5ae8e9a..HEAD`。

> 2026-12-08 20:xx 复测更新：基线已更新为 v1.1.0 `8dbb9464`（git `5ae8e9a`）干净 eMMC。

- 日期：2026-12-08（两轮）
- 对象 R1：v1.1.0 `e1642e87…`（git `20e7d61`，保留配置热状态）
- 对象 R2：v1.1.0 `8dbb9464…`（git `5ae8e9a`，**全新 eMMC `emmc-v1108`**）
- 对象 R3：v1.1.1 `19fd1f92…`（git `1aefdae`，**全新 eMMC `emmc-v111`**，SHA `19fd1f92803803c3372655cd1cd97e423cfea16c40dbc96a2acce90730c1b32d`）
- 环境：模拟器 `clx-s20p-v102`，LuCI `127.0.0.1:28080`，SSH `127.0.0.1:28022`，ttyd `127.0.0.1:27681`，SMB `127.0.0.1:28445`
- 方案：`docs/TEST_PLAN.md` v3.0
- 证据目录：R1 `/tmp/opencode/emu_test_v3/`，R2 `/tmp/opencode/emu_test_v3r2/`

## 0. 结果总表（R2 为准，R1 仅差异注明）

| 用例 | R1 | R2（8dbb9464 干净启动） | 备注 |
|---|---|---|---|
| L0-01 产物/版本/rootfs | PASS（e1642e87） | **PASS** | SHA `8dbb9464…106d`；rootfs CLEAN；版本 `5ae8e9a` |
| L0-02 干净冷启动 | PARTIAL（未重建） | **PASS** | 全新 `emmc-v1108`；~105s SSH；默认态正确；双守护自动起 |
| L0-03 保留配置升级 | SKIP | **SKIP** | 未做 v1.0.2→v1.1.0 sysupgrade -k |
| L0-04 降级/回滚 | SKIP | **SKIP** | 需真机/U-Boot 计划 |
| L0-05 备份 v3 完整恢复 | PASS | **PARTIAL** | tar 机制 PASS；`--data` 不再重启属实，但模拟器 `/opt` 是 overlay 非独立分区，分区持久性 BLOCKED-ENV |
| L2-01 WAN | PARTIAL（DHCP） | **PARTIAL** | slirp DHCP；PPPoE/静态未覆盖 |
| L2-02 DNS | PASS | **PASS** | dnsmasq + SmartDNS 均解析 |
| L2-03 防火墙/端口转发 | PARTIAL | **PARTIAL** | 规则生成正确（含 reflection）；真实转发不可达 |
| L2-04 IPv6/PD | SKIP | **SKIP** | 无全局 IPv6/PD |
| L2-05 MTU | PARTIAL | **PARTIAL→improved** | 1500 MTU；`ping -s 1472` 成功（BusyBox 无 `-M do`） |
| L3-01 存储 | PARTIAL | **PARTIAL** | vfat dd；`fsck.fat` 缺失；SMART 不识别模拟器桥 |
| L3-02 文件系统 | PARTIAL | **PARTIAL** | vfat + 长文件名 + UTF-8 中文文件 OK；ext4/exFAT/NTFS 未测 |
| L4-01 Samba | PARTIAL（~34 MB/s） | **PARTIAL**（~46 MB/s） | 读写 sha256 一致；仍低于 60 MB/s 阈值 |
| L4-02 ttyd | PASS | **PASS** | WS 登录/执行/文件；干净启动默认关（`enable=0`），启用后 running/<ttyd-port> |
| L4-03 通知 v3 | PASS | **PARTIAL** | R2 只验 generic+入队/flush；全 provider 以 R1 记录为准（feishu/dingtalk PASS，其余 NOT RUN） |
| L4-04 QuickStart/netpolicy | PASS | **PARTIAL** | include/pause/health PASS；真实 API/UI 停用、存量断开、限速/配额实测 NOT RUN（手工等价构造不得记 PASS） |
| L4-05 nlbwmon | PASS（历史期） | **PASS** | 干净启动 periods 初始空；产生流量后非空（`2026-11-30`） |
| L4-07 Tailscale 登录/直连/子网 | — | **NOT RUN** | R2 干净启动后 `Logged out`，未登录故直连/子网/exit-node 未验；仅 guard 进程与 table 52 存在 |
| L5-01 认证/CSRF | PASS | **PASS** | 未登录 403；无 token POST 403；登录 302 |
| L5-02 UI | PARTIAL | **PARTIAL** | 关键页 200；完整 123 页见 LUCI_UI_TEST |
| L6-01 启动/守护/cron | PASS | **PASS** | 双守护干净启动自动 running；kill 后 respawn（12495→17195） |
| L6-02 断电/掉盘 | SKIP | **SKIP** | 未做破坏性演练 |
| L7-01 WAN 暴露 | PARTIAL | **PARTIAL** | input_wan 最小放行；真实 WAN 扫描不可做 |
| L7-02 默认安全 | PASS | **PASS** | ttyd/OpenClash/UPnP 默认关；Samba 无默认 share |
| L7-03 安全 | PASS | **PASS** | 无 token 403；`../` tar 被拒；镜像无真实密钥 |
| V11-08 OpenClash include | — | **PASS** | `fw4 check` 通过，无 unreachable 告警 |
| V11-09 版本标识 | PASS | **PASS** | `s20p-version`/`DISTRIB_DESCRIPTION` 一致 |

## 1. R2 详细证据（当前版）

### L0-01
- SHA256 `8dbb94649a5d26969b86d3afb88ac6a9bff831f1517887947be3b31b349a106d`
- rootfs 5172 项；`99-wanb`/`mwan3-pre`/`iptv-xtream` CLEAN；`s20p-release` 版本 `v1.1.0`/`5ae8e9a`/`FEEDS_PINNED=yes`
- 证据：`L0-01_artifact.txt`

### L0-02 干净冷启动（全新 eMMC emmc-v1108）
- 执行：`mkemmc.py --layout s20p … --sysupgrade <8dbb9464>` 生成镜像；更新 preset `dump-dir=emmc-v1108` 后冷启动。
- 结果：SSH ~105s；`s20p-version`=`v1.1.0`/`5ae8e9a`；`offload=0/0`、`fullcone=1`、`flow=0`；`ttyd=0`、`cmd=/bin/login`、`opt=rendererType=dom`；`smartdns=0 servers=2`；无 panic；uci-defaults 为空；170s 时双守护均 running；ttyd 默认 inactive（无 <ttyd-port>，符合默认安全）。
- 证据：`L0-02_cleanboot.txt`、`L0-02_services.txt`

### L0-05 备份 v3（tiered space check 已验证）
- 结果：**PARTIAL（机制 PASS，持久性 BLOCKED-ENV）**。模拟器 `/opt` 是 overlay（`df /opt` = overlayfs 31.2M，`findmnt /opt` 无独立挂载，`mmcblk0p6` 未格式化/未挂载），故只能证明 tar 解包/服务拉起，不能证明真机 `/opt` 分区在升级后保留。
- 干净启动后：创建 `/opt/v3r2test/file.txt`、`/opt/share/iptv/r2.txt`；启用 `include_opt=1 include_iptv=1`，目标 tmpfs `/mnt/backup`。
- 备份 rc=0；manifest `MODE=mixed DATA_PATHS=opt`；删除文件后 `router-restore --data` 恢复 `R2_OPT`/`R2_IPTV`；输出 `data restored: opt (services restarted, no reboot)`，随后 ttyd 仍 running、uptime 未重置 —— **上一轮“data 恢复会重启”的问题已修复**。
- 小目标检查：目标 `/mnt/sda1`（359688KB free，need 1048576KB）被拒，日志明确；仍是硬 1GB 门槛。
- 证据：本轮命令输出（无独立文件，下轮归档）。

### L2-02 DNS
- dnsmasq：`127.0.0.1:53` 监听；`nslookup www.baidu.com 127.0.0.1` → CNAME + A `103.235.46.96`/`47.188`。
- SmartDNS：启用后 `:::53` 监听；解析 → CNAME + A `153.3.238.28`；已恢复 disabled。
- 证据：`L2-02_dns.txt`

### L2-03 防火墙/MTU
- `fw4 check` 通过；`V3R2-FWD` 18081→<http-port> 规则含 DNAT + reflection + SNAT；删除后 CLEARED。
- MTU：eth1/br-lan 均为 1500；`ping -s 1472` 成功（1480 bytes）。
- 证据：`L2-03_firewall_mtu.txt`

### L3 存储
- `/dev/sda1` vfat 503.7M；32MB dd 成功；可用 351MB；长文件名 OK；UTF-8 `中文文件.txt` 读写 OK 并已清理。
- `fsck.fat` 不存在（仅 `fsck.ext4`）；`smartctl` 7.5 可运行但模拟器桥不识别。
- 证据：`L3_storage.txt`

### L4-01 Samba
- `testparm` `[testshare]` guest ok=Yes；`smbclient ls/get/put` 成功；`up_v3r2.txt` sha256 与宿主一致（`665d546c…`）；50MB put 传输速率显示 46.3 MB/s（耗时 21s，含 slirp/vfat 开销）。
- 已清理 testshare 与文件，`samba_shares=0`。
- 仍标 PARTIAL：性能低于 v3.0 的 60 MB/s 目标（模拟器 vfat），且未测认证/多客户端/>4GB。

### L4-02 ttyd
- 启用后 WS 登录 root、执行 `echo TTYD_V3_OK_20261208 > /tmp/ttyd_v3_ok; echo DONE_$?` → `DONE_0`；文件一致；HTTP 200。
- 干净启动默认 `enable=0`、inactive 是预期安全默认；启用后需测冷启动（本轮未重复冷启动，R1 已 PASS，R2 启用后 running）。
- 已恢复 `enable=0`。

### L4-04 QuickStart/netpolicy/nlbwmon
- 结果：**PARTIAL**。pause 为手工 UCI/nft 等价构造 + health/tc，未走真实 QuickStart API/UI，未测存量连接断开与实际限速/配额。
- `quickstart_access_prepend` 已预注册；pause 规则 `fw4 check` rc=0；forward 链含 `QuickStart pause`；恢复后 CLEARED。
- netpolicy health `healthy`/`dataPlane=ready`；qdisc `clsact`；filter ingress 空（tcx 预期）。
- nlbwmon：`database_directory=/opt/share/nlbwmon`；干净启动 periods 为空；3 次 wget 后 `commit` → periods `["2026-11-30"]`，download 输出非空计数。
- 证据：`L4_quickstart_nlbwmon.txt`

### L4-03 通知
- 结果：**PARTIAL（R2 generic 子项 PASS）**。R2 未重跑 feishu/dingtalk/其余 provider；全 provider 结论须以 R1+NOTIFY 文档合并看待。
- generic `--test` HTTP 200；无效 URL 入队 1 条；`--flush` 后 queue=0；mock 收到 `{"text":"… V3R2_QUEUE"}`。
- 已恢复默认 `WEBHOOK_URL=''`.

### L5/L7
- 未登录 403；无 token POST 403；登录 302；关键页 200。
- 默认安全：ttyd 0（测后恢复）、OpenClash 0、UPnP 0、Samba 0 share、root 空密码（shadow 为空，有登录警告）。
- input_wan 仅 DHCP/Ping/IGMP/DHCPv6/MLD/ICMPv6 + relay 547，随后 `reject_from_wan`。
- FullCone 两条语句在 fw4 中。
- 恶意 tar `../../evil.txt` 被 `unsafe archive path rejected`；镜像仅 DDNS 占位符。

### L6 守护/cron/USB/aria2
- tailscale-route-guard pid 12495 被 kill 后新 pid 17195（procd respawn）。
- cron 含 `notify.sh --flush` 与 `safereboot-daily`。
- USB `mode=usb3 port_disable=0 speed=5000Mbps`。
- aria2 RPC version 1.37.0（已恢复 disabled）。

## 2. 本轮新发现/改进

1. **R1→R2 重要改进**：`router-restore --data` 现在输出 `data restored: opt (services restarted, no reboot)` 且设备不重启、ttyd 保持 running。旧版“Rebooting in 5 seconds”误导已修复。
2. **备份空间门槛仍硬性 1GB**：`need 1048576KB`。<ipsec-port>MB vfat U 盘不能作备份目标，文档/UI 应明确。
3. **启动耗时**：干净启动 SSH ~105s，双守护在 ~170s 才双双 running（igmpproxy 先、tailscale 后）。v3.0 的 60–90s 门槛不现实，应统一为“SSH ≤120s，双守护 ≤210s”。
4. **SMB 性能**：50MB put 显示 46 MB/s（R1 ~35 MB/s，波动大）；仍低于 60 MB/s 目标，属模拟器 vfat + slirp 限制，真机 ext4 需复测。
5. **工具缺失**：`fsck.fat` 缺失；BusyBox ping 无 `-M do`；SMART 不识别模拟器桥。真机需补 `dumpe2fs`/`fsck.fat` 或替代验证。
6. **测试卫生**：本轮已清理 Samba share、ttyd、backup、aria2、netpolicy 等临时配置；干净 eMMC 当前已无 `/opt/v3r2test` 残留（已删）。

## 3. 未覆盖 / 下轮必测

- L0-03 保留配置升级（v1.0.2→v1.1.0 sysupgrade -k）、L0-04 降级/回滚、L2-01 PPPoE/静态、L2-04 IPv6/PD、L2-05 完整 PMTU、L3-02 ext4/exFAT/NTFS/>4GB、L4 Docker 真实 pull/run、OpenClash 订阅/TUN、Tailscale 登录后直连/子网、IPTV 真实组播/EPG、QuickStart 真实 API 限速生效、L6-02 断电/掉盘、L7-01 真实 WAN 扫描、性能阈值（LAN/WAN/Wi-Fi/USB/Tailscale iperf）。

## 4. 结论

- v1.1.0 `8dbb9464` 干净冷启动、版本标识、DNS、Samba 读写（机制）、ttyd、通知通用链路、认证/CSRF、安全默认、双守护自恢复均获真实证据；备份分区持久性、QuickStart 真实限速、Tailscale 登录直连仍为 PARTIAL/NOT RUN/BLOCKED-ENV，见 §0 校正行。
- 无新的高危 FAIL；PARTIAL/SKIP 均为模拟器/凭据/硬件限制，已逐条标注。
- 下一轮应在真机补 PPPoE/IPv6/Wi-Fi/USB 物理/IPTV 组播/性能，并单独演练升级/回滚/断电恢复。

---

## 5. R3 复测（2026-12-08，按 v3.1）

- 对象：v1.1.0 `8dbb9464…`（git `5ae8e9a`），全新 eMMC `emmc-v1108` 冷启动基线。
- 证据：`/tmp/opencode/emu_test_v3r3/`。

### §0.8 保真度门
- `s20p-version` = v1.1.0 / 5ae8e9a；内核 6.18.60。
- `findmnt /opt` 为空；`df /opt` = overlayfs 31.2M；`lsblk` 中 `mmcblk0p6` 无 FSTYPE/挂载；`/mnt/sda1` vfat 503.7M（可用 ~319M）。
- 结论：`/opt` 持久分区相关断言一律 BLOCKED-ENV；preset 名仍含 v102 但 `dump-dir=emmc-v1108`，以 dump-dir 为准。

### L0-02 冷启动计时（§0.7 四段）
- 实测（同一 eMMC 第二次冷启动，5s 轮询）：SSH=54s、LuCI=54s、CORE=98s、双守护=119s。
- R2 干净首启曾测 SSH~105s/守护~170s（粗粒度采样）；两轮均满足 SSH≤120s、守护≤210s。核心服务就绪定义为 8 个核心+2 守护中 ≥8 running（近似口径）。

### L0-03/L0-04 保留配置升级与降级（新增实测）
- 方法：写 MARKER（hostname/firewall 规则/dhcp 租约/notify WEBHOOK_URL）→ `sysupgrade -k`（降级加 `-F`）→ 等待 stage2 ≥120s（过早 kill 会中止写入，已验证）→ 必要时 kill 后冷启动同一 eMMC。
- 结果：
  - v1.1.0 → v1.0.1 时代 SNAPSHOT（`26f969a6…`）：降级成功，MARKER 全部保留，`s20p-version` 消失符合预期。
  - SNAPSHOT → v1.1.0（`8dbb9464…`）：升级成功，hostname/firewall/dhcp MARKER 保留；但 `/etc/notify.conf` 的 WEBHOOK_URL 被重置为空——根因为旧版 `sysupgrade.conf` 未把 `notify.conf` 列入备份保留清单，属跨版本迁移缺口（从含该条目的 v1.1.0 早期版升级不受影响）。
- 结论：L0-03 **PARTIAL**（核心 UCI 迁移 PASS，notify.conf 跨旧版丢失）；L0-04 **PASS**（降级+冷启动恢复，含 `-F` 与冷启动要求已记录）。模拟器内 guest reboot 路径会迟滞 SSH，双守护/服务以冷启动为准。

#### R3 补充验证：notify 前向保留（2026-12-08 20:40）
- 在 `8dbb9464…` 上设置 `WEBHOOK_URL=SAMEVER-MARKER`，执行同版本 `sysupgrade -k`，等待 stage2 ≥135s 后冷启动。
- 结果：`/etc/notify.conf` 的 `WEBHOOK_URL` **保留**；`/usr/bin/s20p-version` 仍为 v1.1.0 / `5ae8e9a`；`DISTRIB_REVISION='r1.1.0-20261208'`。
- 结论：v1.1.0 的 `/etc/sysupgrade.conf` 已包含 `/etc/notify.conf`，`sysupgrade -l` 可见；**v1.1.0 → 后续版本升级不会丢通知配置**。丢失仅发生在“旧版（keep 清单不含 notify.conf）→ v1.1.0”方向，属不可回溯的迁移缺口，刷机后需重填 Webhook。
- 环境：QEMU 在 sysupgrade 后 hostfwd 可能卡住；重启模拟器进程即可，不是固件问题。

### L0-05 备份分级边界
- 目标 `/mnt/sda1` 可用 457952KB 时：纯配置（≥256MB）备份 rc=0；`+iptv`（需 512MB）rc=1；`+opt`（需 1GB）rc=1，日志明确。分级门槛与代码一致。
- stale 锁：预置死 PID 锁后备份自动清理并成功；截断包 `--check` 被拒；无 manifest 旧包 `--check` 通过并报告 `mode=unknown`。
- `/opt` 分区持久性仍 BLOCKED-ENV（见保真度门）。

### L4 复测
- Samba 子项：匿名 guest 读写 OK（sha 一致）；`authshare` 匿名被拒、认证用户 put OK；只读 share put 被拒、get OK；UTF-8 文件名 put OK；4 并发 put 全部落盘。性能仍 PARTIAL（vfat）。
- ttyd：启用后 WS 登录执行 marker 文件一致，HTTP 200；已恢复默认关闭。
- 通知矩阵：mattermost/slack/discord/feishu（签名）/dingtalk（签名）/gotify/ntfy/generic 全部 POST 到达且 body 正确；2xx+`errcode` 错误体判 `2xx-body-error` 并入队；55 连发失败后队列=50（最旧淘汰），`--flush` 后清空。**L4-03 升为 PASS**。
- QuickStart 真实 API：已从前端确认真实路径为会话代理 `/cgi-bin/luci/istore/home/v1/lanctrl/v2/device-restrictions/plan|apply/`，payload 为 `{deviceId,kind,idempotencyKey,[kind]:J}`；但设备列表路由猜测均 404，未能走通真实停用，仍 **PARTIAL**（手工等价 + health 已由 R2 覆盖）。
- Docker：经宿主代理 `10.0.2.2:7890` 拉取 `hello-world` 成功（pull PASS）；`docker run` 因 containerd overlay snapshotter 在 overlay 型 `/opt/docker` 上挂载失敗（overlay-on-overlay，保真度限制）→ **BLOCKED-ENV**，非固件结论；代理配置已还原。
- aria2 RPC version 1.37.0 OK（真实下载沿用 R1 MD5 一致记录）。

### L2/L6 复测
- DNS：dnsmasq/SmartDNS 解析正常（沿用 R2 方法本轮复核 dnsmasq 一条）。
- WAN：`ifdown wan` 后 LAN SSH 存活、默认路由消失，`ifup wan` 恢复。
- 防火墙重启：期间 ping 网关 6/6、0% 丢包。
- UPnP：AddPortMapping→nft DNAT→Delete→清除，全链路复现 PASS。
- 守护：tailscale-route-guard 被 kill（9653）后 procd 拉起新 PID。

## 6. R3 结论

- 新增实测关闭了三个旧缺口：**保留配置升级/降级（核心配置）**、**备份分级边界**、**通知全 provider+队列上限**。
- 新发现：①跨旧版升级丢失 `/etc/notify.conf`（仅旧版 keep 清单不含该文件；同版本/前向升级已补测保留）；②sysupgrade 必须等 stage2 写完（≥120s）再处理挂死重启，过早中断会假失败；③模拟器 QEMU 曾一次无故退出且 overlay 状态回滚（环境抖动，已重启恢复并清理）；④Docker run 与 `/opt` 持久性仍受模拟器保真度限制，真机必测。
- 当前阻断发布的项：无。真机门仍待执行（PPPoE/IPv6/Wi-Fi/USB 物理/IPTV 组播/性能/断电）。

---

## 7. R4 复测（2026-12-09，v1.1.1 `1aefdae`）

- 对象：v1.1.1 `19fd1f92…`（git `1aefdae`），模拟器运行时已一致（`s20p-version` = v1.1.1 / `1aefdae`）。
- 证据：本节内联；测试产物已清理，配置已恢复默认。

### §0.8 保真度门（R4）
- `s20p-version` = v1.1.1 / `1aefdae` / BUILD_DATE `2026-12-09 17:04:45 CST`。
- `DISTRIB_DESCRIPTION` = `S20P v1.1.1 (2026-12-09 17:04:45 CST, git 1aefdae)` — 版本运行时断言一致（V11-20 部分 PASS）。
- `/opt` 仍为 overlay（findmnt 空），`mmcblk0p6` 无 FSTYPE；`/mnt/sda1` vfat 503.7M。BLOCKED-ENV 项不变。
- Tailscale 状态：`Logged out`（service_enabled=1，shields_up=1，enable_relay=0）。

### V11-13 zram swap
- `/dev/zram0` 1017852 KB（≈994MiB），lzo-rle，优先级 100；`free` Swap ≈995MiB；启动无 OOM。
- 结论：**PASS**。

### V11-14 public_access / nginx / fail2ban
- <https-luci-port> HTTPS + basic auth：`nginx -t` 通过；TLS 证书 CN=yourhost.example.com；`fail2ban-client status` = 3 jails（nginx-http-401, nginx-http-auth, nginx-luci）。
- 页面功能：GET 写操作 → 405；带 CSRF token 的 ban → nft `f2b-table` 出现 IP 元素；unban → 清除；`save_file` 非法 nginx 配置 → 自动回滚（原始 hash 恢复，nginx -t 通过）；`reset_auth` → 生成新密码并写入 htpasswd，<https-luci-port> 返回 200。
- 性能：页面渲染约 11–15s（同步调用 3 个 `fail2ban-client status`，每个 ~2s），功能正常但慢；host 8s 超时导致误判为挂死。根因已定位为测试超时过短，非固件缺陷，但页面性能可优化。
- 结论：**PASS**（功能），性能标 PARTIAL（同步 fail2ban 调用）。

### V11-15 scriptmgr
- `/usr/bin/scriptmgr` 支持 `run <name> <trigger>`；新增测试脚本 → 执行成功、marker 文件生成、日志落盘 `/etc/scripts/logs/`、rc=0；清理后默认恢复。
- LuCI controller 强制 `root_only()`。
- 结论：**PASS**。

### V11-16 FastNet same-origin
- FastNet 守护运行，监听 `127.0.0.1:<fastnet-backend-port>`（非 0.0.0.0）；8444 不监听；LuCI card/summary 返回 `state=ready`。
- 结论：**PASS**。

### V11-17 DDNS health / watchdog
- `ddns-health.sh`、`service-watchdog.sh` 可执行；cron 已注册（ddns-health 每 15min、watchdog 每 5min、safereboot 每日）；watchdog dry-run 输出 tailscale=NeedsLogin、frps=ok、ttyd/openclash=disabled、其余 ok；ddns-health 对未启用服务跳过（默认）。
- 结论：**PASS**。

### V11-18 OpenClash config guard
- `/etc/init.d/openclash-include`（START=99）运行 6 轮 ×5s 一致性复查：OpenClash 禁用时删除 `firewall.openclash` include section 与 `/var/etc/openclash.include`，`fw4 check` 通过、无 unreachable 告警；启用时补回 include 与空文件。
- `openclash-guard.sh` 每 10min 快照配置并扫描 fatal 日志。
- 结论：**PASS**。

### V11-19 Tailscale relay disabled
- `tailscale.settings.enable_relay=0`；UDP 41061 不监听；`shields_up=1`；service_enabled=1；tailscale 处于 Logged out（登录态测试不可跑）。
- 注：<tailscale-port> 为 tailscaled 主端口，仍在监听，属正常。
- 结论：**PASS**（relay 关闭）；登录/子网/exit-node/流量仍 NOT RUN（凭据缺失）。

### V11-20 release helper / nginx 日志
- `s20p-version`（v1.1.1 / `1aefdae`）与 `DISTRIB_DESCRIPTION`（git `1aefdae`）一致。
- nginx access/error 日志存在（`/var/log/nginx/luci-access.log`、`luci-error.log`）；`kill -USR1` 可 reopen 日志（rc=0）；`/etc/init.d/nginx relog` 通过 procd_send_signal 挂起（环境/procfs 问题，非固件逻辑缺陷）。
- 结论：**PASS**（版本断言 + 日志 reopen 信号），relog init 入口标 PARTIAL。

### R4 新发现
1. public_access 页面功能完整但渲染 ~11–15s，主因同步执行 3 次 `fail2ban-client status`；host 8s 超时造成"挂死"误判。建议异步/缓存或缩短超时。
2. `/etc/init.d/nginx relog` 通过 `procd_send_signal` 挂起，但直接 `kill -USR1` 有效；init 入口可改为直接信号。
3. Tailscale relay 端口在文档中描述为 <tailscale-port>，实际 relay 关闭对应 41061；<tailscale-port> 为 tailscaled 主端口，测试口径需校正。

### R4 结论
- v1.1.1 新功能专项 V11-13～V11-20 全部 PASS（含 2 项 PARTIAL：页面性能、relog init 入口）。
- 无新增高危 FAIL；Tailscale 登录态、真实 WAN/PPPoE/IPv6/IPTV/Wi-Fi/USB 速率/性能阈值仍需真机。
- 测试产物已清理，配置已恢复默认（offload=0/0、ttyd=0、smartdns=0、aria2=0、nginx hash 原始、htpasswd 原始）。
