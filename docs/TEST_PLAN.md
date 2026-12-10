# S20P 固件测试方案 v3.1（分层覆盖修订版）

> **当前基线已更新到 v1.1.1**（SHA `19fd1f92803803c3372655cd1cd97e423cfea16c40dbc96a2acce90730c1b32d`，git `1aefdae`，BUILD_DATE `2026-12-09 17:04:45 CST`）。v3.0/v3.1 的目标 SHA 需随 `docs/RELEASE` 与 `s20p-version` 三方同步刷新。

- 日期：2026-12-08
- 目标：**v1.1.1**，SHA256 `19fd1f92803803c3372655cd1cd97e423cfea16c40dbc96a2acce90730c1b32d`，git `1aefdae`，内核 `6.18.60`（当前运行时已一致）
- 基线生成规则：SHA/git 只作为本轮冻结点；每次重建必须用 `sha256sum`、`docs/RELEASE_v1.1.0.md`、`s20p-version` 三方一致性重新生成基线，禁止只改其中一处。
- v1.1.1 新增功能专项（必须补用例）：zram swap、public_access/nginx/fail2ban、scriptmgr、FastNet same-origin、DDNS health/watchdog、OpenClash config guard、Tailscale relay 关闭、release helper 与 nginx 日志。
- 历史：v2.1 详细用例保留在 `docs/TEST_PLAN_V2.1.md`；本文件是当前执行方案。
- 配套：`docs/TEST_COVERAGE_MATRIX.md`（覆盖矩阵）、`docs/TEST_EXECUTION_V2.md`（v1.0.2/v1.1 台账）、`docs/LUCI_UI_TEST.md`、`docs/BACKUP.md`、`docs/NOTIFY.md`。
- 原则：**不把 HTTP 200 / 进程存活 / 端口监听当充分条件**；每条功能必须有数据面、配置面、日志面或安全面证据。

---

## 0. 总则

### 0.1 分层

| 层 | 范围 |
|---|---|
| L0 交付/升级 | 产物、版本、feed pin、clean flash、保留配置升级、降级回滚、U-Boot 救援 |
| L1 硬件/平台 | eMMC、USB2/3、网口、Wi-Fi、LED/按键/温度/RTC/watchdog |
| L2 网络基础 | WAN DHCP/PPPoE、IPv6、MTU、NAT/FullCone/offload、DHCP/DNS、防火墙/端口转发/DMZ、UPnP、VLAN/IPTV |
| L3 存储/文件 | overlay/opt、文件系统、SMART、hd-idle、磁盘满/只读/IO 错误、大文件/UTF-8 |
| L4 服务/应用 | Samba、aria2、Docker、OpenClash、SmartDNS、DDNS、frps/ddnsto/cloudflared/lucky/nps/easytier、IPTV、nlbwmon、taskplan、通知、reachability、QuickStart/netpolicy、iStore、ttyd、UPnP、WOL/TurboACC |
| L5 管理/UI/CLI | LuCI 登录/CSRF/CRUD/校验、123 页面、卡片、移动端、SSH/ttyd/CLI |
| L6 运维/可靠性 | 启动顺序、procd/守护、cron、备份锁、日志、NTP、断电/掉盘、长稳、升级回滚 |
| L7 安全/暴露面 | WAN 入站、默认口令、服务暴露、SSH、CSRF、路径穿越/注入、密钥、TLS/签名 |

### 0.2 每个功能的测试维度

| 代号 | 维度 | 最低要求 |
|---|---|---|
| B | 基线 | 默认值、干净启动、服务状态 |
| F | 功能 | 真实业务数据面 |
| N | 负向 | 非法输入、权限拒绝、错误配置 |
| P | 持久化 | 冷启动/升级后保留 |
| R | 故障恢复 | 杀进程/断网/掉盘/断电/恢复 |
| S | 性能 | 吞吐/延迟/并发/资源（有阈值） |
| C | 安全 | 暴露面/越权/注入/密钥 |
| U | 兼容/升级 | clean flash/keep config/降级/旧备份 |
| I | UI/CLI | 页面 CRUD/校验/CLI 等价 |

### 0.3 环境矩阵

| 环境 | 用途 |
|---|---|
| E1 干净 eMMC 冷启动 | 首启默认、uci-defaults |
| E2 保留配置升级 | 配置迁移、旧文件清理 |
| E3 模拟器 | 功能/回归/负向/自动化 |
| E4 真机 | Wi-Fi/USB 物理/IPv6/IPTV/性能/安全 |
| E5 多客户端 | 并发、权限、限速、配额 |
| E6 故障注入 | 断网/掉盘/磁盘满/服务杀/断电 |

### 0.4 优先级与退出标准

- **P0**：刷机/升级/回滚、网络连通、DNS、防火墙、备份恢复、ttyd/SSH、安全暴露面。
- 分母按环境：`PASS 分母 = 适用用例`，不得把真机专属项放进模拟器 P0 分母。模拟器门（E1/E3）要求适用 P0 100% PASS；真机门（E4）要求适用 P0 100% PASS 后才可发布。
- **P1**：Samba/aria2/Docker/OpenClash/Tailscale/IPTV/nlbwmon/QuickStart/netpolicy/通知。适用项 ≥90% PASS。
- **P2**：iStore/WOL/Lucky/主题/移动端/长尾功能。
- 无未关闭高危安全问题；性能只在 §0.5 适用条件满足时设为门槛；PARTIAL/BLOCKED 必须写明限制与责任环境，不得汇总升级。
- 风险接受：SKIP/BLOCKED 项必须有负责人、真机计划日期和发布风险说明；没有计划的 P0 SKIP 视为未通过。

### 0.5 性能基线（建议阈值，真机复测后固化）

| 项目 | 最低 | 目标 |
|---|---|---|
| LAN→WAN NAT 吞吐 | ≥800 Mbps（千兆） | ≥900 Mbps |
| WAN→LAN | ≥800 Mbps | ≥900 Mbps |
| 2.4G Wi-Fi | ≥100 Mbps | ≥200 Mbps |
| 5G Wi-Fi | ≥400 Mbps | ≥700 Mbps |
| SMB 顺序写（ext4） | ≥60 MB/s | ≥100 MB/s |
| SMB 顺序读（ext4） | ≥<http-port> MB/s | ≥120 MB/s |
| USB3 顺序写 | ≥100 MB/s | ≥200 MB/s |
| Tailscale 直连 | ≥50 Mbps | ≥100 Mbps |
| OpenClash 代理 | ≥100 Mbps | ≥300 Mbps |
| 并发连接 | 1000 条不 OOM | 5000 条 |
| 24h 内存增长 | <5% | <2% |

适用性硬约束（v3.1）：上表只在“真机 + 有线 + ext4/USB3 真实链路 + 明确工具”时作为门槛。模拟器 slirp/vfat 结果只记观测值（`OBSERVED`），不直接判 FAIL；条件不满足时写 `BLOCKED-ENV` 或 `PARTIAL`，并列明缺失条件（FS、链路速率、客户端数、工具、持续时间）。测量必须写工具、参数、重复次数和中位数，禁止用一次 `smbclient put` 的瞬时 kb/s 当吞吐结论。

### 0.6 结果分类（v3.1）

| 结果 | 含义 | 是否计入分母 |
|---|---|---|
| PASS | 适用环境内，功能+配置/进程/端口/规则/日志多面证据齐全 | 是 |
| PARTIAL | 已证一部分，剩余部分受明确限制；必须写“已证/未证” | 是（不计 PASS） |
| BLOCKED-ENV | 环境保真度不足，无法验证该断言（如 `/opt` 非独立分区、slirp 无 PPPoE） | 否（但计入风险清单） |
| NOT RUN | 未执行（含凭据缺失、未登录） | 否，必须排期 |
| N/A | 该环境按设计不适用 | 否 |
| FAIL | 适用环境内精确预期不满足 | 是 |

手工/UCI 等价构造最多记 PARTIAL，不得记 PASS；真实 UI/API/数据面缺一不可时不得升级。冒烟脚本 `PASS=47` 只是状态层门，不得替代功能层结论。

### 0.7 启动时序（v3.1）

冷启动必须记录四段时延（以 QEMU 启动为 T0）：SSH 可登录 ≤120s；LuCI 200 ≤150s；核心服务（network/firewall/dnsmasq/dockerd/quickstart/samba4/nlbwmon/frps/tailscale）≤180s；双守护（igmpproxy-guard/tailscale-route-guard）≤210s。至少重复 2 次冷启动，记录 console 时间戳与 `logread` 时间戳；单次 `sleep` 后采样不能证明自启。

### 0.8 环境保真度门（v3.1，先于功能用例）

每轮开始必须输出并归档：固件 SHA、`s20p-version`、QEMU cmdline/preset/dump-dir、hostfwd 列表、USB vvfat 大小、`lsblk -f`、`mount`、`findmnt /opt`、`df -h /opt /mnt/sda1 /`。特别检查：模拟器中 `/opt` 常是 overlay（非独立分区），`mmcblk0p6` 可能未格式化/未挂载；在此环境下，`/opt` 持久化、`iptv-private` 建目录、Docker data-root 持久性只能记 BLOCKED-ENV，不得用 tar 解包成功冒充分区持久性 PASS。

---

## 1. P0 详细用例

### L0-01 产物、版本与 rootfs 清洁

> 基线注意：当前仓库 `firmware/...bin` SHA `19fd1f92…`，模拟器运行时为 v1.1.1 `1aefdae`（`emmc-v111`，2026-12-09 冷启动验证一致）。

- 前置：v1.1.0 构建完成；`sha256sum`/`tar`/`unsquashfs` 可用。
- 步骤：
  ```sh
  ART=firmware/immortalwrt-mediatek-filogic-supergateway_s20p-squashfs-sysupgrade.bin
  MAN=firmware/immortalwrt-mediatek-filogic.manifest
  sha256sum "$ART"; grep -E '^(tailscale|frps|ddns-scripts|quickstart|quickstart-netpolicy|nlbwmon|ttyd) ' "$MAN"
  grep -E '^mwan3 |^luci-app-mwan3 ' "$MAN" && echo UNEXPECTED_MWAN3 || echo SINGLE_WAN_OK
  mkdir -p /tmp/v3_rootfs && tar -xf "$ART" -C /tmp/v3_rootfs
  unsquashfs -l /tmp/v3_rootfs/sysupgrade-supergateway_s20p/root > /tmp/v3_rootfs.list
  grep -E '99-wanb|mwan3-pre|iptv-xtream' /tmp/v3_rootfs.list || echo CLEAN
  unsquashfs -cat /tmp/v3_rootfs/sysupgrade-supergateway_s20p/root etc/s20p-release
  ```
- 精确预期：当前冻结 SHA=`8dbb9464…106d`（重建后按 §0 基线规则刷新）；tar 含 kernel/root/CONTROL；manifest 无 mwan3，tailscale=1.104.6、frps=0.70.1、ddns-scripts=2.8.7；rootfs 无 `99-wanb-mwan3-route`、`mwan3-pre`、`iptv-xtream`；`/etc/s20p-release` 的 VERSION/GIT 与 `docs/RELEASE_v1.1.0.md`、`DISTRIB_DESCRIPTION` 三方一致。
- 判定：SHA/版本/清洁任一不符 → FAIL，停止后续。
- 证据：`L0-01_artifact.txt`。
- 失败动作：核对构建日志、`stamp-release.sh`、`owrt/files` 清理；重新构建。

### L0-02 干净刷机冷启动

- 前置：E1；v1.1.0 eMMC 镜像已生成。
- 步骤：用 `mkemmc.py --layout s20p --sysupgrade <本轮ART>` 生成全新 eMMC，并让 preset 的 `dump-dir` 指向它；冷启动并计时；再冷重启同一 eMMC 一次复核持久化。只 kill QEMU 重启旧镜像不算干净刷机。
- 精确预期：按 §0.7 时序：SSH ≤120s、LuCI ≤150s、核心服务 ≤180s、双守护 ≤210s；LuCI 200；`s20p-version`=v1.1.0；`offload=0/0`、`fullcone=1`、`flow=0`、单 WAN、无 mwan3；`/etc/uci-defaults` 为空；无 panic/OOM/segfault。
- 判定：启动失败或默认值不符 → FAIL。
- 证据：`L0-02_boot.txt` + console 日志。
- 失败动作：查串口日志、uci-defaults、firstboot 脚本。

### L0-03 保留配置升级（sysupgrade -k）

- 前置：E2；准备 v1.0.2 或上一版配置（含 hostname、防火墙规则、DHCP 租约、备份 subdir、ttyd、通知、USB 模式）。
- 步骤：
  ```sh
  # 旧版写入 MARKER 并 commit
  # 通过 LuCI/CLI sysupgrade -k 刷入 v1.1.0
  # 启动后核对
  ```
- 精确预期：MARKER 全部保留；`s20p-version`=v1.1.0；无旧 `99-wanb`/mwan3 残留；服务启动正常；旧备份可被 v1.1.0 识别；配置迁移无报错。
- 判定：配置丢失、旧文件残留、服务不启 → FAIL。
- 证据：`L0-03_upgrade.txt`、升级前后 `uci export`。
- 失败动作：查 `/etc/uci-defaults`、`sysupgrade.conf`、`/etc/config` 迁移脚本。

### L0-04 降级/回滚/factory reset

- 前置：E1/E2；准备 v1.1.0 与 v1.0.2/原厂镜像、备份。
- 步骤：v1.1.0 → 旧版 sysupgrade；factory reset；从备份恢复；核对 SSH/LuCI/网络。
- 精确预期：能启动、能登录、配置可恢复；不出现分区错乱/变砖；版本号正确。
- 判定：无法启动或无法恢复 → FAIL。
- 证据：`L0-04_rollback.txt`。
- 失败动作：按 `docs/FLASH_GUIDE.md` 用 U-Boot/GPT/factory 备份救援。

### L0-05 备份 v3 完整恢复

- 前置：v1.1.0；`/opt`、Docker 卷、IPTV 目录有可识别文件；USB/备份目标可写。
- 步骤：
  ```sh
  # LuCI: 系统→定时备份，选 config+Docker+opt+IPTV，立即备份
  # 删除/改名测试文件，勾选“同时恢复数据”恢复
  # 核对 manifest、文件、服务
  ```
- 精确预期：归档含 `s20p-backup.manifest`（MODE/DATA_PATHS）；恢复后 `/opt`、Docker 卷、IPTV 文件回来；系统路径拒绝；空间不足/校验失败有明确报错；失败可回滚。空间门槛按内容分级验证边界：纯配置 ≥256MB、含 IPTV/自定义路径 ≥512MB、含 Docker/`/opt` ≥1GB（各测 1 次“不足拒绝”和 1 次“刚好足够通过”，配置-only 不得被 1GB 门槛误拒）。`/opt` 持久性前提见 §0.8。
- 判定：数据缺失、覆盖错误、恢复后服务不启 → FAIL。
- 证据：`L0-05_backup_restore.txt`、manifest、恢复前后 `find`。
- 失败动作：查 `router-restore` 日志、锁、空间预检、manifest 解析。

### L2-01 WAN DHCP/PPPoE/静态 IP

- 前置：E4 真机；PPPoE 账号或静态参数。
- 步骤：分别配置 DHCP/PPPoE/静态；断线重拨；检查默认路由/DNS/连通性。
- 精确预期：三种模式均能上网；默认路由正确；DNS 可解析；重拨后自动恢复；日志无 crash loop。
- 判定：任一模式不通或重拨不恢复 → FAIL。
- 证据：`L2-01_wan.txt`。
- 失败动作：查 `ifstatus wan`、`logread -e pppd`、防火墙 zone。

### L2-02 DNS 链路（dnsmasq/SmartDNS/OpenClash）

- 前置：E3/E4；三种 DNS 模式分别测试。
- 步骤：dnsmasq 默认；启用 SmartDNS；启用 OpenClash DNS 劫持；`nslookup`/`dig`；断开上游。
- 精确预期：至少一条链路可用；切换后无 DNS 黑洞；上游故障有回退/报错；OpenClash 与 SmartDNS 冲突时行为明确。
- 判定：LAN 客户端 DNS 失败 → FAIL。
- 证据：`L2-02_dns.txt`。
- 失败动作：查 53/6053/<clash-dns-port> 监听、`/tmp/etc/smartdns`、`dhcp.@dnsmasq`。

### L2-03 防火墙/NAT/端口转发/DMZ/hairpin

- 前置：E3；一台 LAN 客户端 + 一个可访问服务。
- 步骤：端口转发 TCP/UDP；DMZ；hairpin（LAN 访问 WAN IP）；非法端口/协议；`fw4 check`。
- 精确预期：转发生效且仅目标端口；DMZ 行为符合配置；hairpin 可回环；非法规则被拒；重启后规则保留。
- 判定：转发不生效/越权开放/规则丢失 → FAIL。
- 证据：`L2-03_firewall.txt`、nft 规则。
- 失败动作：查 zone/rule/nft/`fw4 check`。

### L2-04 IPv6/RA/DHCPv6/PD

- 前置：E4 真机/支持 IPv6 的上游。
- 步骤：WAN DHCPv6/PPPoE IPv6；LAN RA/DHCPv6；客户端获取地址；防火墙放行/拒绝；PD 前缀。
- 精确预期：客户端有全局 IPv6；能访问 IPv6 站点；无 IPv6 泄漏/错误放行；PD 正确下发。
- 判定：无地址/不通/防火墙错误 → FAIL。
- 证据：`L2-04_ipv6.txt`。
- 失败动作：查 `ifstatus wan6`、`odhcpd`、RA 配置。

### L2-05 MTU/PMTU

- 前置：E3/E4；Tailscale/PPPoE/IPTV 场景。
- 步骤：`ping -M do -s` 逐级；`ip link` MTU；大包传输；Tailscale `--size`。
- 精确预期：路径 MTU 内大包不丢；超过 MTU 有正确 ICMP/分片；Tailscale 1280 正常。
- 判定：大包黑洞/连接卡死 → FAIL。
- 证据：`L2-05_mtu.txt`。
- 失败动作：查接口 MTU、PPPoE MTU、防火墙 MSS clamp。

### L3-01 存储挂载/fsck/SMART/磁盘满

- 前置：E4；USB/eMMC/opt。
- 步骤：挂载/卸载/热插拔；`fsck`；`smartctl`；填满分区；只读挂载。
- 精确预期：自动挂载；fsck 无错误；SMART 可读；磁盘满时服务不崩溃且有明确日志；只读时回退/告警。
- 判定：掉盘/数据损坏/服务崩溃 → FAIL。
- 证据：`L3-01_storage.txt`。
- 失败动作：查 `dmesg`、`block info`、`mount`、`df`。

### L3-02 文件系统兼容（ext4/exFAT/NTFS/vfat）

- 前置：E4；分别准备各文件系统 U 盘。
- 步骤：挂载、读写、权限、长文件名、UTF-8、>4GB 文件。
- 精确预期：支持范围内可读写；vfat 4GB 限制有明确报错；无 panic。
- 判定：挂载失败/数据损坏 → FAIL。
- 证据：`L3-02_fs.txt`。
- 失败动作：查内核模块、`mount` 参数、`dmesg`。

### L4-01 Samba 功能/权限/多客户端/性能

- 前置：E3/E5；共享目录 ext4；两个客户端。
- 步骤：匿名/认证共享；读写；权限；多客户端并发；大文件；长文件名/UTF-8；`testparm`；SMB 速度。
- 精确预期：认证/权限符合配置；读写 sha256 一致；多客户端无损坏；大文件/UTF-8 正常。性能门槛仅当“真机 + ext4 + 有线千兆”时按 §0.5 判定；模拟器 vfat/slirp 只记观测值并标 BLOCKED-ENV/PARTIAL。子项必须拆开记：匿名、认证用户、只读、拒绝写、多客户端并发、>4GB（ext4）、子目录/长文件名/UTF-8，不得合并成一个 PASS。
- 判定：越权/读写失败/性能低于阈值 → FAIL。
- 证据：`L4-01_samba.txt`。
- 失败动作：查 `smbstatus`、`testparm`、`log.smbd`、挂载/文件系统。

### L4-02 ttyd 功能/冷启动/WAN 抖动/安全

- 前置：E1/E3；ttyd enable=1；空密码/设密码两种。
- 步骤：WS 登录 root；执行 marker 命令；冷启动；`ifdown/ifup wan`；未授权访问；`rendererType=dom`。
- 精确预期：命令回显+文件落盘；冷启动自动 running；WAN 抖动后自动恢复；无密码时仅 LAN 可达/WAN 不可达；页面不空白。
- 判定：空白/退出/命令不执行/WAN 暴露 → FAIL。
- 证据：`L4-02_ttyd.txt` + 收帧日志 + 截图。
- 失败动作：查 `99-ttyd` hotplug、init respawn、`uv_run`、防火墙。

### L4-03 通知 v3 全 provider/签名/队列/轮转

- 前置：E3；mock webhook + 真实 provider 可选。
- 步骤：Mattermost/Slack/Discord/飞书/钉钉/Gotify/ntfy/自定义模板；签名；空 URL；2xx 错误体；队列上限；`--flush`；日志轮转。
- 精确预期：各 provider body 正确；签名通过；错误体入队；队列 ≤50；flush 清理；日志 5MB 轮转。
- 判定：发不出/签名错/队列丢/日志爆 → FAIL。
- 证据：`L4-03_notify.txt` + mock 请求日志。
- 失败动作：查 `/etc/notify.conf`、`notify.sh`、curl 状态、队列目录。

### L4-04 QuickStart 停用/恢复/netpolicy/限速

- 前置：E3/E5；LAN 客户端 MAC；netpolicy 启用。
- 步骤：真实 API/UI 停用一台设备；验证 UCI+nft+forward；恢复；启用 netpolicy；配置限速/配额；实测吞吐/计数。
- 精确预期：必须走真实 UI/API（记录请求与响应）；pause 生效并断开已建立连接；恢复后清除；netpolicy health=healthy；tc/eBPF 生效；限速/配额用真实流量证明达到配置值（`iperf3`/大文件前后对比）。仅手工 UCI+nft 等价构造或仅 health 正常时，最多记 PARTIAL。
- 判定：停用不生效/限速不生效 → FAIL。
- 证据：`L4-04_quickstart.txt`。
- 失败动作：查 `quickstart-access.nft`、`firewall.quickstart_access_prepend`、`quickstart-netpolicy` 日志、tc。

### L5-01 LuCI 认证/CSRF/RBAC

- 前置：E3；root 空密码/设密码。
- 步骤：未登录访问；登录；CSRF-less POST；普通用户；注销；会话过期。
- 精确预期：未登录跳转；无 token POST 403；越权拒绝；注销失效；会话过期。
- 判定：未授权可写/CSRF 通过 → FAIL。
- 证据：`L5-01_auth.txt`。
- 失败动作：查 uhttpd/rpcd/ACL/session。

### L5-02 LuCI 全页面与 CRUD

- 前置：E3；Playwright 真实浏览器。
- 步骤：由 `menu.d`/controller 生成页面清单后巡检（不得手写猜测 URL）；关键页新增/修改/删除/校验/错误提示/回滚；负向注入后端故障（停 quickstart/dockerd/rpcd、拔盘、满盘）看错误态；移动端视口、Argon/Aurora 主题、中英语言各抽测。
- 精确预期：页面 200 且内容渲染只是必要条件；CRUD 必须落 UCI 并回读；非法输入拒绝；后端故障时不白屏/不误报成功；移动端可用。
- 判定：白屏/<ipsec-port>/保存不生效/非法值写入 → FAIL。
- 证据：`L5-02_ui.txt` + 截图。
- 失败动作：查浏览器 console、uhttpd 日志、UCI。

### L6-01 启动/守护/cron 冲突

- 前置：E1/E3。
- 步骤：冷启动并按 §0.7 计时；杀 igmpproxy/tailscaled/ttyd/quickstart；检查 respawn；cron 同时触发 safereboot/backup（锁）/notify（队列）/taskplan；至少 2 次冷启动。
- 精确预期：服务自动恢复；无 crash loop；safereboot 与备份锁不冲突；任务不丢/不重复。
- 判定：服务不自启/重启循环/任务冲突 → FAIL。
- 证据：`L6-01_boot_guard.txt`。
- 失败动作：查 procd、`/etc/init.d`、crontab、锁文件。

### L6-02 断电/掉盘/写失败

- 前置：E6；USB 写入中；备份中。
- 步骤：kill QEMU/断电；拔盘；只读/满盘；重启后检查。
- 精确预期：文件系统无损坏；服务恢复；备份锁 stale 可恢复；无 panic。
- 判定：FS 损坏/无法启动/数据永久丢失 → FAIL。
- 证据：`L6-02_powerloss.txt`。
- 失败动作：fsck、备份恢复、日志分析。

### L7-01 WAN 暴露面扫描

- 前置：E4；公网 IP。
- 步骤：`nmap`/外部扫描 WAN；核对 firewall 规则；并输出服务暴露面清单：每个监听端口的 bind 地址、所属 zone、鉴权方式、默认开关（uhttpd/dropbear/wsdd2/avahi/smbd/frps/tailscaled/aria2/OpenClash controller/Docker）；UPnP/aria2/frps/ttyd/OpenClash/SSH 端口逐项核对。
- 精确预期：只开放文档声明的端口；ttyd/OpenClash/Samba/SSH 不对 WAN 开放；UPnP 无越权映射。
- 判定：出现未声明开放端口 → FAIL（高危）。
- 证据：`L7-01_wan_scan.txt`。
- 失败动作：查 firewall zone/rule、UPnP lease、服务 bind。

### L7-02 默认口令/服务暴露

- 前置：E1/E4。
- 步骤：空密码/弱密码；ttyd/OpenClash/Samba/UPnP 默认状态；WAN 访问。
- 精确预期：默认无 root 密码时提示设置；ttyd/OpenClash 默认关闭；Samba 默认不匿名；UPnP 默认关闭；WAN 不可达管理面。
- 判定：默认可未授权访问 → FAIL（高危）。
- 证据：`L7-02_default_security.txt`。
- 失败动作：查 UCI 默认值、init enable、firewall。

### L7-03 CSRF/路径穿越/命令注入/密钥

- 前置：E3；备份/通知/恢复/文件名输入。
- 步骤：无 token POST；`../` 路径；shell 元字符；镜像/备份搜索 token/密码/密钥。
- 精确预期：拒绝/转义/不泄露；备份不含明文密钥（或明确加密/权限）；镜像不含 token。
- 判定：可穿越/可注入/密钥泄露 → FAIL（高危）。
- 证据：`L7-03_security.txt`。
- 失败动作：查脚本引号/校验、备份排除、镜像内容。

---

## 2. P1/P2 覆盖清单

> 详细步骤优先复用 `docs/TEST_PLAN_V2.1.md` 对应 ID；本表保证“功能 × 维度”不漏项。

| 用例 | 功能 | 维度 | 优先级 | 关键预期 | 参考 |
|---|---|---|---|---|---|
| L4-05 | Docker pull/run/volume/network/disk | B/F/N/P/R/S | P1 | 镜像可拉/容器可跑/卷可挂/重启策略/磁盘满报错 | v2.1 E3/H3 |
| L4-06 | OpenClash 配置/内核/API/DNS/TUN/订阅 | B/F/N/P/R/S | P1 | API 200、代理可用、DNS 不黑洞、订阅可更新 | v2.1 E4/H2 |
| L4-07 | Tailscale 登录/直连/子网/exit node/流量页 | B/F/N/P/R/S/C | P1 | 登录、直连、路由、guard、流量页 | v2.1 G2/C14 |
| L4-08 | IPTV igmpproxy/udpxy/M3U/ysp-live/EPG | B/F/N/P/R | P1 | 组播流可播、M3U 200、EPG 更新 | v2.1 G1/G5 |
| L4-09 | nlbwmon 数据/周期/重启/DB | B/F/P/R | P1 | periods/download 非空、重启保留 | v2.1 H9 |
| L4-10 | taskplan 全部任务类型 | B/F/N/P/R | P1 | 12 种 stype 均执行/不误重启 | v2.1 E9 |
| L4-11 | DDNS IPv4/IPv6/provider/重试 | B/F/N/R | P1 | 取址/更新/失败重试 | v2.1 E6 |
| L4-12 | frps/ddnsto/cloudflared/lucky/nps/easytier | B/F/N/P/C | P1 | 进程/配置/真实连接/日志 | v2.1 E7 |
| L4-13 | aria2 HTTP/BT/断点/限速/目录 | B/F/N/P/S | P1 | 下载 MD5/BT/断点/限速 | v2.1 E8 |
| L4-14 | iStore 安装/更新/卸载/索引 | B/F/N/P | P1 | 安装/更新/卸载成功 | v2.1 C7 |
| L4-15 | WOL/TurboACC/LinkEase/主题/axonhub | B/F/N | P2 | 功能可用/默认安全 | 新增 |
| L5-03 | 移动端/多浏览器/主题/i18n/UTF-8 | I/U | P2 | 布局/编码/兼容 | 新增 |
| L6-03 | 24h/72h 长稳/反复重启 | R/S | P1 | 无 OOM/泄漏/服务漂移 | v2.1 G8/G9 |
| L6-04 | 日志轮转/pstore/logread | B/R | P1 | 5MB 轮转、崩溃可查 | v2.1 G3 |
| L6-05 | NTP/时区/时间跳变 | B/F/R | P2 | cron/TLS/日志时间正确 | 新增 |
| L7-04 | 镜像/备份密钥扫描 | C | P0 | 无明文 token/密码 | 新增 |
| L7-05 | TLS/证书/通知签名 | C/R | P1 | 证书校验/签名失败入队 | v1.1 NOTIFY |

---

## 3. v1.1.x 新功能专项（必须单独过）

### 3.1 v1.1.1 新增功能专项

| ID | 功能 | 精确预期 |
|---|---|---|
| V11-13 | zram swap | `/dev/zram0` 约 994MiB、lzo-rle；`free` Swap ≈995MiB；启动无 OOM；低内存压力下仍可用 |
| V11-14 | public_access/nginx/fail2ban | <https-luci-port> HTTPS + basic auth；`nginx -t` 通过；3 jails；`nginx-http-401` 日志抓取；IP ban/unban；文件保存/回滚；GET 写操作 405 |
| V11-15 | scriptmgr | 脚本列表/执行/日志/权限；非 root 拒绝；长任务不拖启动 |
| V11-16 | FastNet same-origin | 仅 127.0.0.1:<fastnet-backend-port>；<https-luci-port> 同源；8444 不监听；card/summary `state=ready` |
| V11-17 | DDNS health/watchdog | `ddns` 服务健康、失败重试、watchdog 重启、日志 |
| V11-18 | OpenClash config guard | 禁用时移除 include，启用补回，开机 30s 复查，无 unreachable 告警 |
| V11-19 | Tailscale relay 关闭 | peer relay UDP 41061 不监听（<tailscale-port> 为 tailscaled 直连主端口，必须监听）；`RelayServerPort=nil`；shields-up/accept-routes 策略正确 |
| V11-20 | release helper/nginx 日志 | nginx error/access 日志 reopen；`s20p-version` 与 `DISTRIB_DESCRIPTION` 一致；版本运行时断言 |


### 3.2 v1.1.0 新功能专项

| ID | 功能 | 精确预期 |
| V11-01 | 备份 v3 manifest | 归档含 `s20p-backup.manifest`，MODE/DATA_PATHS 正确 |
| V11-02 | 恢复数据 | `/opt`、Docker 卷、IPTV、自定义路径恢复；系统路径拒绝 |
| V11-03 | 恢复失败回滚 | 空间不足/校验失败/中断后服务与数据可回滚 |
| V11-04 | 通知 v3 provider | Mattermost/Slack/Discord/飞书/钉钉/Gotify/ntfy body 正确 |
| V11-05 | 通知签名 | 钉钉加签/飞书签名通过；错误签名入队 |
| V11-06 | 通知错误体 | 2xx+errcode/code/ok=false 判失败并入队 |
| V11-07 | Tailscale 官方 1.104.6 | 版本、cleanup guard、登录/直连、route guard |
| V11-08 | OpenClash include 服务 | 禁用移除 include、启用补回、开机 30s 复查 |
| V11-09 | 版本标识 | `s20p-version`/`/etc/s20p-release`/`DISTRIB_DESCRIPTION` 一致 |
| V11-10 | feed pin | 官方/custom feed commit 固定；feeds update 不漂移 |
| V11-11 | LuCI 修复回归 | 通知空 URL、Tailscale 状态、Cloudflared、Lucky、BusyBox hostname |
| V11-12 | 备份锁/safereboot | 备份中 safereboot 等待/放弃；stale 锁恢复 |


---

## 4. 执行顺序

1. **P0 交付/升级**：L0-01 → L0-02 → L0-03 → L0-04 → L0-05。
2. **P0 网络/安全**：L2-01 → L2-02 → L2-03 → L2-04 → L2-05 → L7-01 → L7-02 → L7-03。
3. **P0 服务/恢复**：L4-01 → L4-02 → L4-03 → L4-04 → L5-01 → L6-01 → L6-02。
4. **P1 功能**：Docker/OpenClash/Tailscale/IPTV/nlbwmon/taskplan/DDNS/iStore/aria2/Samba 扩展。
5. **P1 可靠性/性能**：L6-03/04/05、性能基线。
6. **P2 长尾**：WOL/TurboACC/LinkEase/主题/移动端。

---

## 5. 证据与判定

- 证据路径：`/tmp/opencode/emu_test_v3/<ID>_*.txt`、`*.png`、`*_logdiff.txt`。
- 每例前后 `logread` 差分；致命日志必须为空（pstore/ramoops 启动字样除外）。
- PASS：功能数据面 + 配置/进程/端口/规则/日志至少 3 面一致。
- PARTIAL：模拟器/凭据/硬件限制；必须写限制与已证部分。
- FAIL：任一精确预期不满足；记录证据，不静默修复。
- 测试后恢复：除非用例验证持久化，所有临时配置/服务/文件必须恢复。

---

## 6. E2E 场景与跨功能交互（v3.1 新增，P0/P1 必测）

组件 PASS 不等于用户可用。以下场景必须在对应环境完整走通，并记录每一步证据：

| 场景 | 路径 | 关键风险 |
|---|---|---|
| S1 新装日常上网 | clean flash → 设 root 密码 → PPPoE/DHCP → Wi-Fi 入网 → 浏览 → 重启后仍可用 | 首启默认、WAN/DNS/防火墙、Wi-Fi |
| S2 保留配置升级 | 旧版写入 MARKER（网络/Wi-Fi/防火墙/租约/ttyd/通知/USB/备份调度）→ `sysupgrade -k` → 冷启动核对 → 旧备份 `--check` | 配置迁移、旧文件残留、`/opt` 数据 |
| S3 远程接入 | Tailscale 登录 → 直连/中继判定 → 子网路由/exit node → frps/cloudflared/ddnsto 选一验证真实连通 → guard 恢复 | table 52、accept-routes、MTU、凭据 |
| S4 影音与文件 | IPTV 组播/udpxy 播放 → aria2 下载 → SMB 读写校验 → Docker 应用运行 → 备份并恢复数据 | 组播、磁盘/权限、备份停服务一致性 |
| S5 故障恢复 | WAN 断线/重拨、杀关键服务、拔盘/满盘、通知断网入队、safereboot 与备份锁冲突、冷启动复测 | 守护、队列、锁、日志、持久化 |
| S6 安全边界 | WAN 外部扫描、LAN 未登录/弱口令、恶意备份/路径穿越、无 token POST、镜像/备份密钥扫描 | 暴露面、越权、泄露 |

跨功能组合矩阵（至少覆盖行内组合，不得只测单点）：

| 组合 | 必测断言 |
|---|---|
| OpenClash DNS × SmartDNS × dnsmasq × Tailscale 路由 | 三种模式切换无 DNS 黑洞；Tailscale 网段不被错误代理/劫持 |
| QuickStart pause × 已建立连接 × netpolicy 限速/配额 × nlbwmon | pause 断开存量连接；限速后 `iperf3` 达标；nlbwmon 计数同步增长 |
| Docker × 备份/恢复 × `/opt` | 恢复停服务顺序正确；卷数据回来；镜像层缺失行为有明确提示 |
| Samba/aria2 × USB 模式切换 × 挂载 | 切换前停服务/卸盘，切换后回挂且服务恢复；忙碌时拒绝切换 |
| 通知队列 × WAN 中断 × cron flush | 断网入队不丢，恢复后按序发送，队列上限淘汰最旧有日志 |
| safereboot × router-backup 锁 × taskplan | 备份中不重启；stale 锁可恢复；任务不丢不重 |
| ttyd × WAN hotplug × firewall | WAN 抖动后自动恢复；WAN 侧不可达 ttyd |
| UPnP × firewall reload × lease 持久 | reload 后映射可重建，过期租约清理，无越权端口 |

## 7. 变更影响回归与追溯（v3.1 新增）

- 每轮先生成变更清单：固件 git diff 文件、包版本 diff、UCI 默认值 diff、`RELEASE` 变更项、`BACKLOG` 新项。
- 每个变更项必须映射到至少 1 个用例（PASS/PARTIAL/BLOCKED/NOT RUN）；无映射的变更不得宣布“全量通过”。
- 回归分级：冒烟 47 项（状态层）每次必跑；功能层按变更影响选跑；发布前全量 P0/P1 适用项必跑；真机项单独成册。
- 证据包必须包含：环境指纹（§0.8）、`uci export` 前后 diff、`ubus service list` 相关段、`ss -lntup`、`nft list ruleset` 相关链、`logread` 差分、命令原始输出；`/tmp` 证据需在本轮结束时归档清单（路径+SHA256），不得只写“本轮命令输出”。

## 8. 与 v2.1 的关系

- v2.1 的 A–H 详细步骤仍可作为参考实现；v3.0 用 L0–L7 重新组织，并补齐 v1.1.0 新功能、负向、安全、性能、升级/恢复。
- 任何 v2.1 用例与本文件冲突时，以本文件（v3.0）为准。
