# S20P 测试覆盖矩阵与 v3.0 分层计划（复盘）

- 日期：2026-12-08
- 当前最新固件：**v1.1.1**，SHA256 `19fd1f92803803c3372655cd1cd97e423cfea16c40dbc96a2acce90730c1b32d`，git `1aefdae`
- 当前测试方案：`docs/TEST_PLAN.md` v3.1（基线 SHA/git 必须随当前固件刷新；v2.1 归档为 `docs/TEST_PLAN_V2.1.md`）
- v1.1.1 新增功能：zram swap、public_access（nginx/fail2ban/TLS/acme）、scriptmgr、FastNet same-origin、DDNS health watchdog、OpenClash config guard、Tailscale relay 关闭、release helper/nginx 日志。
- 结论：v2.1 的用例数量不少，但它是“按历史用例清单”组织的，不是“按功能层 + 风险维度”组织的；v3.0 已按 L0–L7 × 9 维重构，并补齐 v1.1.0 新功能、升级/恢复、安全与性能缺口。
- 使用说明（v3.1）：本文 §1 是“功能×风险”清单（保真度盘点），不是当前状态；`现有覆盖` 列的 A–H 引用为 v3.0 编写时的历史口径。当前是否通过以 `docs/TEST_EXECUTION_V3.md` 为准，判定口径见 TEST_PLAN §0.6。§2 是对 v2.1 的复盘，不要当作 v3.x 的现行缺陷清单。

---

## 1. 先分层：我们平常到底在用哪些功能

### L0 交付与升级层

| 功能 | 主要风险 | 现有覆盖 |
|---|---|---|
| 产物 SHA256/格式/manifest/rootfs 清理 | 刷到旧产物、残留 mwan3/旧脚本 | A1–A5（v1.0.2） |
| 版本标识 `s20p-version`/`/etc/s20p-release` | 版本与 Release 不一致 | v1.1.0 发布说明有记录，TEST_PLAN 无 |
| feed pin / 可复现构建 | 上游漂移、包版本变化 | NEXT_BUILD 有记录，TEST_PLAN 无 |
| 干净刷机（不保留配置） | 首启默认值、uci-defaults | B 阶段部分覆盖 |
| 保留配置升级（sysupgrade -k） | 配置迁移、旧文件残留 | **未覆盖** |
| 降级/回滚/factory reset | 变砖、分区损坏 | **未覆盖** |
| U-Boot TFTP/GPT/factory 备份恢复 | 刷坏后无法救援 | **未覆盖**（真机项） |

### L1 硬件/平台层

| 功能 | 主要风险 | 现有覆盖 |
|---|---|---|
| eMMC 分区/overlay/`/opt` | 分区错、overlay 满、重启丢数据 | B4/D1 部分 |
| USB 2.0/3.0、热插拔、供电 | 掉盘、480/5000 速率、挂载失败 | B9/G6/H11 部分 |
| 以太网 LAN/WAN 2.5G | 协商速率、丢包、错包 | 仅基础连通性 |
| Wi-Fi 2.4/5G、WPA2/WPA3、漫游、WED | 射频/驱动/校准/吞吐 | **SKIP（需真机）** |
| LED/按键/reset/风扇/温度/RTC/watchdog | 硬件状态与恢复 | **未覆盖**（真机项） |

### L2 网络基础层

| 功能 | 主要风险 | 现有覆盖 |
|---|---|---|
| WAN DHCP/PPPoE/静态 IP | 拨号失败、默认路由、DNS | 仅 slirp DHCP；PPPoE **未覆盖** |
| IPv4/IPv6、RA/DHCPv6/PD | IPv6 不通、防火墙泄漏 | **未覆盖**（模拟器受限） |
| MTU/PMTU/分片 | 大包丢、Tailscale/IPTV 异常 | Tailscale 有 ping size；系统级 **未覆盖** |
| NAT/FullCone/offload/conntrack | NAT1 失效、offload 与 NAT1 冲突 | H1/D3 部分 |
| LAN 桥/DHCP/静态租约/100 客户端 | 地址冲突、租约耗尽 | C5/v1 部分 |
| 防火墙 zone/forward/port forward/DMZ/ hairpin | 暴露面、回环 NAT | **端口转发/DMZ/hairpin 未覆盖** |
| UPnP/NAT-PMP | 映射失败、权限/租约/安全 | E11 实际映射；安全/租约 **未覆盖** |
| 路由/策略路由/Tailscale 子网路由 | 断连、table 52 被清 | B-005/G2 部分 |
| VLAN/IPTV 组播 | 组播不通、IGMP 崩溃 | G1/IPTV 仅进程层，真实流 **SKIP** |

### L3 存储/文件层

| 功能 | 主要风险 | 现有覆盖 |
|---|---|---|
| 挂载/fsck/SMART/hd-idle | 坏盘、休眠不生效 | 仅进程/挂载 |
| USB 文件系统 ext4/exFAT/NTFS/vfat | 兼容性、权限、4GB 限制 | 仅 vfat |
| 磁盘满/只读/IO 错误 | 服务崩溃、备份失败 | **未覆盖** |
| 备份/恢复数据（/opt、Docker、IPTV） | 恢复不完整、覆盖式丢文件 | v1.1 BACKUP/LUCI_UI_TEST 有，TEST_PLAN 无 |
| 大文件/长文件名/UTF-8 | SMB/备份/恢复失败 | **未覆盖** |

### L4 服务/应用层

| 功能 | 主要风险 | 现有覆盖 |
|---|---|---|
| Samba4 共享/认证/guest/权限/多客户端/大文件/性能 | 读写失败、越权、速度慢 | E10 实际读写；权限/多客户端/大文件/性能 **不足** |
| aria2 RPC/HTTP/BT/断点/限速/目录权限 | 下载失败、目录不存在 | E8 仅 HTTP 20MB |
| Docker data-root/pull/run/volume/网络/磁盘/重启策略 | 拉不起、vfat 不支持、磁盘满 | E3/H3 仅配置源；真实 pull/run **不足** |
| OpenClash 配置/内核/API/DNS 劫持/TUN/订阅/故障切换 | 代理不通、DNS 污染、崩溃 | E4/H2 仅 API；订阅/TUN/DNS **不足** |
| SmartDNS 上游/缓存/DoT/DoH/故障切换/与 OpenClash 冲突 | DNS 黑洞 | E5 仅基础解析 |
| DDNS IPv4/IPv6/provider/凭据/重试 | 更新失败 | E6 仅取址；真实 provider **SKIP** |
| frps/ddnsto/cloudflared/lucky/nps/easytier | 进程在但连不上、配置错 | E7 仅进程/页面；真实连接 **SKIP/PARTIAL** |
| IPTV：igmpproxy/udpxy/M3U/ysp-live/channel_sync/EPG | 组播不通、频道失效 | G1/G5 仅进程；真实流/EPG **SKIP** |
| nlbwmon 数据/周期/DB 持久/重启 | 页面空白、历史丢失 | H9 部分 |
| taskplan 全部任务类型（reboot/poweroff/network/restartwan/closewan/clearmem/sysfree/disreconn/disrereboot/customscript/upwifi/downwifi/restartlan） | 任务不执行、误重启 | E9 仅 customscript |
| 通知 v3：Mattermost/Slack/Discord/飞书/钉钉/Gotify/ntfy/自定义模板/签名/队列/轮转 | 发不出、签名错、队列丢 | E12 仅 mock POST + 队列；v1.1 NOTIFY 有补充，TEST_PLAN 未覆盖全 provider |
| reachability 自定义站点/interval=0/失败超时/缓存 | 卡片错误 | E13 基础通过 |
| QuickStart 设备列表/停用/恢复/静态 IP/卡片 | 停用不生效、卡片空白 | H7 手工等价；真实 API/UI **PARTIAL** |
| quickstart-netpolicy 限速/配额/健康/tc | eBPF 不加载、策略不生效 | H8 仅健康/tc；实际限速 **未覆盖** |
| iStore 安装/更新/卸载/索引/后端 socket/TCP 回退 | 页面 500、装不上 | C7 仅页面；安装/更新 **未覆盖** |
| ttyd 登录/命令/冷启动/WAN 抖动/安全暴露 | 空白、退出、无密码暴露 | E2/E2b/E2c 部分；安全 **未覆盖** |
| UPnP 映射/租约/权限/安全 | 映射失败、被滥用 | E11 实际映射；安全 **未覆盖** |
| WOL/TurboACC/LinkEase/主题/axonhub | 功能不可用 | **未覆盖** |

### L5 管理/UI/CLI 层

| 功能 | 主要风险 | 现有覆盖 |
|---|---|---|
| LuCI 登录/session/CSRF/权限 | 越权、CSRF | C1/C13 部分 |
| 123 个页面加载 | 白屏、500 | LUCI_UI_TEST 已巡检 |
| 表单 CRUD/校验/错误提示/回滚 | 保存不生效、脏配置 | 仅关键页 |
| QuickStart/Tailscale/reachability/USB/通知/备份页面 | 卡片/表单异常 | 部分 |
| 移动端/多浏览器/主题/语言/UTF-8 | 布局/乱码 | **未覆盖** |
| SSH/ttyd/CLI/s20p-version/logread | 命令不可用 | 部分 |
| iStore 页面/安装/更新/卸载 | 页面异常 | 仅页面 |

### L6 运维/可靠性层

| 功能 | 主要风险 | 现有覆盖 |
|---|---|---|
| 启动顺序/procd respawn/双守护 | 服务不自启、crash loop | E2b/G1/G2 部分 |
| cron 任务/冲突（safereboot/backup/notify/taskplan） | 重启与备份冲突、任务丢失 | G4/D7 部分 |
| 备份锁/空间检查/失败回滚 | 备份损坏、重启中备份 | v1.1 BACKUP 有，TEST_PLAN 无 |
| 日志轮转/logread/dmesg/pstore | 日志爆盘、崩溃无记录 | G3/G9 部分 |
| NTP/时区/时间跳变 | TLS/证书/cron 异常 | **未覆盖** |
| 断电/掉盘/写失败/文件系统损坏 | 数据丢失、变砖 | **未覆盖** |
| 24h/72h 长稳/反复重启/内存泄漏 | 运行一段时间后异常 | v1 24h，v1.1 **未重跑** |
| 升级/降级/配置迁移/回滚 | 升级变砖、配置丢失 | **未覆盖** |

### L7 安全/暴露面层

| 功能 | 主要风险 | 现有覆盖 |
|---|---|---|
| WAN 入站端口（frp/aria2/Tailscale/IPSec 等） | 意外暴露 | B-024 文档，无测试用例 |
| 默认密码/root 密码/ttyd/OpenClash/Samba/UPnP 暴露 | 未授权访问 | **未覆盖** |
| SSH key/密码策略/CSRF/路径穿越/命令注入 | 提权/注入 | 备份脚本部分；系统级 **未覆盖** |
| 镜像/备份中的密钥（notify/DDNS/Wi-Fi/IPTV token） | 泄露 | **未覆盖** |
| TLS/证书/通知签名 | 中间人/签名失败 | 通知签名 v1.1 有；系统级 **未覆盖** |

---

## 2. 现有 TEST_PLAN v2.1 的主要缺陷

### 2.1 基线错位（最严重）

- [v2.1 历史] 方案头部仍是 v1.0.2 SHA `584fcba1…`，而当前最新是 **v1.1.0** `8dbb9464…`（v3.1 已切基线）。
- v1.1.0 新增的备份 v3、通知 v3、Tailscale 官方 feed、OpenClash include 服务、版本标识、feed pin、UI 修复等，**没有对应的 TEST_PLAN 用例**。
- 这会导致“按方案测完”仍然漏掉当前版本最重要的变更。

### 2.2 按历史用例组织，而不是按功能/风险组织

- A–H 是“历史阶段”，不是“功能域”；没有 feature → case 的矩阵，遗漏无法被发现。
- 例如：端口转发、DMZ、hairpin NAT、IPv6、PPPoE、Wi-Fi、iStore 安装、Docker 真实运行、OpenClash 订阅、通知全 provider、QuickStart 限速实际生效，都没有明确用例。

### 2.3 只测“正常路径”，缺少负向/边界/安全

- 大量用例是“启用后能工作”，缺少：错误配置、权限拒绝、磁盘满、文件系统只读、服务被杀、网络抖动、时间跳变、证书过期、队列上限、并发冲突、路径穿越、CSRF、越权、WAN 暴露。
- UPnP/Samba/ttyd/OpenClash 的“默认安全”没有验收标准。

### 2.4 UI 测试“200 即通过”的风险仍在

- v2.1 已说“不把 200 当充分条件”，但 C 阶段大量用例仍以页面加载/一次保存为主；没有覆盖完整 CRUD、校验、错误提示、回滚、移动端/多浏览器。
- LUCI_UI_TEST 的 123 页 200 是“页面可达”，不等于“功能正确”。

### 2.5 功能层深度不一致

- ttyd/Samba/UPnP/nlbwmon 已升级为功能级，但 Docker、OpenClash、DDNS、frps、IPTV、iStore、taskplan 多数仍是状态级。
- “进程在/端口在”不能证明业务可用。

### 2.6 缺少环境矩阵

- 没有区分：干净刷机 / 保留配置升级 / 降级回滚 / 模拟器 / 真机 / 单客户端 / 多客户端。
- 很多结论只在“当前模拟器热状态”成立，不能代表刷机后。

### 2.7 缺少性能与容量验收

- 没有阈值：LAN/WAN/Wi-Fi/SMB/USB/Tailscale/Docker/OpenClash 吞吐、延迟、并发、CPU/内存、磁盘 IOPS。
- 没有大文件（>4GB）、大量小文件、长文件名/UTF-8、磁盘满、并发多客户端。

### 2.8 缺少可靠性/恢复演练

- 没有断电、掉盘、写失败、服务崩溃、配置损坏、升级中断、恢复中断、备份锁冲突、cron 冲突。
- 没有 24h/72h 长稳在 v1.1.0 上重跑。

### 2.9 缺少安全验收

- WAN 暴露面、默认口令、ttyd/OpenClash/Samba/UPnP 暴露、SSH、CSRF、路径穿越、命令注入、镜像/备份密钥、TLS/签名，均无系统用例。

### 2.10 测试卫生问题

- 用例之间共享状态，缺少“每例前重置基线/每例后清理”的约定。
- 手工等价构造有时被记 PASS，应明确 PARTIAL。
- 证据命名/存放不统一，部分用例只有命令没有截图/日志差分。

---

## 3. v3.0 建议结构：8 层 × 9 维

### 3.1 分层

- L0 交付/升级
- L1 硬件/平台
- L2 网络基础
- L3 存储/文件
- L4 服务/应用
- L5 管理/UI/CLI
- L6 运维/可靠性
- L7 安全/暴露面

### 3.2 每个功能至少覆盖 9 个维度

| 维度 | 代号 | 说明 |
|---|---|---|
| 基线 | B | 默认值、干净启动、服务状态 |
| 功能 | F | 真实业务数据面 |
| 负向 | N | 非法输入、权限拒绝、错误配置 |
| 持久化 | P | 重启/冷启动/升级后保留 |
| 故障恢复 | R | 杀进程/断网/掉盘/断电/恢复 |
| 性能 | S | 吞吐/延迟/并发/资源 |
| 安全 | C | 暴露面/越权/注入/密钥 |
| 兼容/升级 | U | 干净刷机/保留配置/降级/旧备份 |
| UI/CLI | I | 页面 CRUD/校验/CLI 等价 |

### 3.3 环境矩阵

| 环境 | 用途 |
|---|---|
| E1 干净 eMMC 冷启动 | 首启默认、uci-defaults |
| E2 保留配置升级 | 配置迁移、旧文件清理 |
| E3 模拟器 | 功能/回归/负向（可自动化） |
| E4 真机 | Wi-Fi/USB 物理/IPv6/IPTV/性能/安全 |
| E5 多客户端 | 并发、权限、限速、配额 |
| E6 故障注入 | 断网/掉盘/磁盘满/服务杀/断电 |

### 3.4 优先级

- **P0**：刷机/升级/回滚、网络连通、DNS、防火墙、备份恢复、ttyd/SSH、安全暴露面。
- **P1**：Samba/aria2/Docker/OpenClash/Tailscale/IPTV/nlbwmon/QuickStart/netpolicy/通知。
- **P2**：iStore/WOL/Lucky/主题/移动端/长尾功能。

### 3.5 退出标准

- P0 用例 100% PASS（真机项可 SKIP 但必须有真机计划）。
- P1 用例 ≥90% PASS，剩余 PARTIAL 必须写明限制。
- 无未关闭的高危安全问题（默认口令、WAN 暴露、越权、注入）。
- 性能达到设定阈值（需在 v3.0 中明确数值）。
- v1.1.0 关键新功能（备份 v3/通知 v3/Tailscale 官方 feed/OpenClash include/版本标识）全部有专项用例。

---

## 4. 建议下一步

1. [已完成] TEST_PLAN 基线已切到 **v1.1.0**（SHA `8dbb9464…`），旧 v1.0.2 内容归档为 `TEST_PLAN_V2.1.md`。
2. 按本文 L0–L7 建立 `feature → case → 结果` 矩阵，先补 P0 缺口。
3. 把 v1.1.0 新功能专项补齐：备份 v3/恢复、通知 v3 全 provider/签名、Tailscale 官方 feed、OpenClash include、版本标识、feed pin。
4. 增加负向/安全/性能/升级/恢复五类用例，不再只测正常路径。
5. 真机项单独排期：Wi-Fi、USB 物理速率、IPv6/IPTV 组播、WAN 暴露面、性能基准。
