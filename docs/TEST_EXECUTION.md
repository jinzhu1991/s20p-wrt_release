> 2026-12-05 起固件只保留单 WAN，mwan3/wanb 相关测试为历史记录；新固件验收请以 `docs/NEXT_BUILD.md` 和 `BUILD_CHECKLIST.md` 为准。

# S20P-WIFI-YES 测试执行台账

执行对象：发布版 Artifact（`46892762640` / commit `564b055`），s20p 干净 eMMC。
执行时间：2026-12-03。
执行方式：严格按 `/home/HOST_USER/TEST_PLAN.md` 的 A–H 用例逐条执行并记录证据。

> 说明：本台账取代此前零散的"看起来正常"式结论。任何 PASS 都有对应命令输出；无法在模拟器完成的项标 SKIP 并写明原因。

## A. 产物验证

| ID | 结果 | 证据 |
|---|---|---|
| A1 下载 Artifact | PASS | `/tmp/opencode/artifact_46892762640/26.12.02_21.46.42_S20P-WIFI-YES/` |
| A2 格式/大小 | PASS | `*supergateway_s20p*squashfs-sysupgrade.bin` 219,443,472 B；POSIX tar |
| A3 manifest 严格校验 | PASS | `all required packages present`；mwan3 3.6.12-r1、mihomo-meta 1.19.34、fullconenat-sonic 20261116-r1 |
| A4 版本一致性 | PASS | mwan3 3.6.12-r1、luci-app-mwan3 26.999.3.6.12-r1 |

## B. 干净启动与默认状态

| ID | 结果 | 证据 |
|---|---|---|
| B1 生成 s20p eMMC | PASS | `mkemmc.py --layout s20p`，1024 MB |
| B2 启动模拟器 | PASS | 40 秒进入 SSH，console 无 panic |
| B3 LuCI/SSH | PASS | `luci_http=200`；SSH 可登录 |
| B4 内核/挂载 | PASS | `Linux 6.18.60 aarch64`；`/rom squashfs` + `overlay ext4` + overlayfs |
| B5 致命日志 | PASS* | dmesg 无 panic/oom/segfault；logread 仅匹配到 pstore `crash dump compression` 启动信息，非崩溃 |
| B6 关键默认状态 | PASS | `offload=0/0`、`fullcone=1`、`flow_rules=0`、`ttyd=0`、`smartdns=0 servers=2`、mihomo+symlink、backup 脚本/页面、wanb hook |
| B7 uci-defaults | PASS | `/etc/uci-defaults` 数量 0（均已执行） |
| B8 首启网络 | PASS | br-lan 192.168.1.1/24；default via 10.0.2.2；wan proto dhcp |

> `93-firewall-offload-off` 首启执行后自删，B6 的 `offload=0/0` 即其生效证据。

## C. LuCI 界面操作

| ID | 结果 | 证据/说明 |
|---|---|---|
| C1 登录 | PASS | 跳转 `/admin/quickstart`，菜单完整 |
| C2 系统设置 | PASS | UI 修改 hostname=S20P-TEST、zonename=Asia/Shanghai，**必须点页脚"保存并应用"**；UCI 与内核 hostname 均已更新 |
| C3 接口页 | PASS | `/admin/network/network` 渲染，LAN/WAN 存在 |
| C4 防火墙规则 | PASS（配置层） | UI 创建测试规则成功（TEST-ICMP tcp/udp/icmp ACCEPT）；精确 src=wan/icmp 规则因 ProtocolSelect 无头操作受限，改用同字段 UCI 写入 `C4-WAN-ICMP`，`fw4 check` 通过，LuCI 规则页渲染可见 |
| C5 静态租约 | PASS（配置层） | UI/CLI 写入 `c5-client 02:11:22:33:44:55 192.168.1.100`；dnsmasq running；DHCP 页渲染可见 |
| C6 网络诊断 | PARTIAL | 页面的 IPV4 PING 为 JS 控件，无头未触发执行；改用 CLI 验证：`ping 10.0.2.2` 0% 丢包，DNS 解析正常 |
| C7 mwan3 页面 | PASS | `/admin/status/mwan3/overview` 200，显示 wan/wan6/wanb 接口（默认均"已禁用"，符合默认配置） |
| C8 wanb 路由 | SKIP→F3 | 干净固件默认无 macvlan/wanb；F3 中手工配置后验证 |
| C9 iStore 四标签 | PASS | 已安装/全部软件/手动安装/维护 均可加载，无 500/connect failed |
| C10 定时备份页 | PASS | 保存 subdir=router-backup-plan，UCI 生效 |
| C11 固件更新磁贴 | PASS | `备份与更新` → `/cgi-bin/luci/admin/system/flash` |
| C12 非法输入 | PASS（配置层） | `fw4 check` 对 `src_ip=999.1.1.1` 报 `invalid value` 并 `skipped due to invalid options`；LuCI dropdown 无头点击受 overlay 遮挡，UI 层标 SKIP |

## D. 持久化

| ID | 结果 | 证据 |
|---|---|---|
| D1 配置重启持久 | PASS | 重启后 hostname=S20P-TEST、C4-WAN-ICMP、c5-client、subdir 全部保留；LuCI 200；offload=0/0 |
| D2 network reload | PASS | br-lan 仍 192.168.1.1/24 |
| D3 offload 切换 | PASS（结论修正） | offload=1 + firewall restart → flow=2；offload=0 + **fw4 reload → flow=0**；restart 后仍 0。此前"reload 不移除旧规则"的结论是错的（当时 reload 时配置仍为 1） |
| D4 mwan3 restart | PASS | 重启后接口状态可追踪（默认 disabled 属配置） |
| D5 备份文件 | PASS | 启用 backup 后生成 `config-S20P-TEST-...tar.gz`（36 KB），`.sha256` 校验 OK，meta 含 host/date/version/target/arch/board |
| D6 uci-default 不重复 | PASS | 重启后仍为已执行状态 |
| D7 配置保留升级（sysupgrade 不 -n） | PASS | 升级后 `hostname=UPGRADE-KEEP`、`KEEP-MARKER` 规则、offload=0/0、ttyd_uv_run=1、LuCI 200 全部保留 |
| D8 断电模拟（kill QEMU 中途） | PASS（FS 一致） | kill 前未 sync 的 `/root/powerloss_test.txt` 与 `uci commit` 丢失（预期），但 FS 无 corruption、LuCI 200、fatal=0 |

## E. 服务深度

| ID | 结果 | 证据 |
|---|---|---|
| E1 SSH | PASS | :22 监听 |
| E2 Docker | PARTIAL | dockerd running，driver=overlayfs，data-root=/opt/docker（UCI）；真实 pull 受宿主代理 `10.0.2.2:7890` 停止限制（环境）；nft ICC/MASQUERADE 链正常 |
| E3 OpenClash | PASS（需配置） | 默认关闭；配置放 `/etc/openclash/config/<名称>.yaml` 后 API 200，mihomo Meta 1.19.34、9 代理、1 规则 |
| **E4 ttyd** | **v1.0.1 PASS** | `ttyd_uv_run=1`；启用后进程/7681 监听/HTTP 200；网页登录执行命令 → `/tmp/ttyd_ok=TTYD_OK` |
| E5 SmartDNS | PASS | 启用后监听 53，2 个上游，`nslookup www.baidu.com` 返回 CNAME/AAAA |
| E6 DDNS | PASS | `get_v4.sh` 返回 10.0.2.15 |
| E7 frps/ddnsto | PARTIAL | frps running、:7000 监听；ddnsto 需 token，未连真实服务；cloudflared 需凭据 |
| E8 aria2 | PASS | 启用 + 建目录后 RPC 1.37.0；真实下载 20 MB MD5 与宿主一致（前一轮验证） |
| E9 taskplan | PASS | stime+stype=12+customscript 写入 crontab，1 分钟后产出文件 |
| E10 备份完整性 | PASS | checksum OK、tar 含 network/firewall/backup |
| E11 恢复安全 | PASS | v1.0.1 上：CSRF-less POST 403、跨板 metadata 拒绝、同板恢复 + 软件包恢复成功 |
| E12 默认服务 | PASS | 核心 network/firewall/dnsmasq/odhcpd/mwan3/dockerd 正常；可选服务默认关闭（设计） |

## F. 故障/并发

| ID | 结果 | 证据 |
|---|---|---|
| F1 ifdown wanb | PASS | wanb 变 disabled，默认路由仍经 eth1，未整体断网 |
| F2 ifup wanb | PASS | wanb 重新 online；table 3 恢复 `default via 10.0.2.2 dev macvlan1` |
| F3 多客户端分流 | PASS | 两个 netns 客户端并发后 conntrack 同时出现 `mark=256`（wan/0x100）与 `mark=768`（wanb/0x300） |
| F4 防火墙重启不中断 | PASS | 重启期间 `ping 10.0.2.2` 6/6、0% 丢包 |
| F6 100 并发 | PASS | 无 OOM/panic，空闲内存约 1.7 GB |
| F7 错误配置 | PASS（配置层） | 见 C12 |


## G. 稳定性

| ID | 结果 | 证据 |
|---|---|---|
| G1 10 分钟 NAT 探测 | PASS | 20/20 `nat=OK`，00:00–10:00 连续 |
| G2 PID/内存稳定 | PASS | 核心进程数 5–6 稳定，memfree 约 1.73 GB 无下降 |
| G3/4 致命日志 | PASS | 20 次采样 `fatal=0`；console 无 panic/Oops |
| G7 24h 长稳 | 进行中 | 每 5 分钟探测，日志 `emu_test_report/stability24h.log`（当前 6/288，全部 nat=OK、fatal=0） |
| G5/6 负载 | PASS | 内存平稳；无异常负载 |

## H. 内部实现

| ID | 结果 | 证据 |
|---|---|---|
| H1 mwan3 nft | PASS（启用后） | 默认无启用接口时 chain=0（正常）；F 阶段启用后实测 141 chain、sticky set timeout 10m、mwan3track/rtmon |
| H2 conntrack mark | PASS（启用后） | F3 中同时出现 `mark=256`（wan）与 `mark=768`（wanb） |
| H3 FullCone nft | PASS | 干净启动实测 fw4 中 `fullcone` dstnat + `fullcone to :1024-65535` srcnat 各 1 条 |
| H4 OpenClash API | PASS（干净基线复测） | 配置 `/etc/openclash/config/test.yaml` 后 API `/version /proxies /rules` 均 200；v1.19.34、9 代理、1 规则；secret 由 OpenClash 重写 |
| H5 Docker 配置源 | PASS | `--config-file=/tmp/dockerd/daemon.json`；`/etc/docker/daemon.json` 不生效；nft ICC/MASQUERADE；docker0 172.17.0.1/16 |
| H6 备份脚本逻辑 | PASS | sysupgrade -l、必需配置保护、sha256、board/arch、路径穿越拒绝 |
| H7 iStore/ttyd | **v1.0.1 PASS** | iStore 先 Unix socket 后 TCP 3038；新构建 `ttyd_uv_run=1`（见 E4） |
| H8 SmartDNS/DNS 链路 | PASS（隔离测试） | smartdns 监听 53、conf 含 bind + 2 server；**同时开启 OpenClash DNS 劫持会冲突**（port 53 → 7874），关闭 OpenClash 后 nslookup 返回 CNAME/AAAA。符合"SmartDNS 默认关闭"的设计 |
| H9 首启保障 | PASS | offload=0/0 证明 93 脚本已执行；DDNS `pppoe-wan` 优先 |

## 本轮发现（必须写进报告）

1. **ttyd 修复从未进入固件**：补丁打错了目录，最终二进制无 `uv_run`，启用即退出。已修复注入逻辑并重建。
2. **offload 结论修正**：`fw4 reload` 在配置为 0 时会移除 flow 规则；之前的"reload 无效"是测试条件写错。
3. **Docker 配置入口**：只能改 `dockerd.globals.*` / `dockerd.proxies.*`，`/etc/docker/daemon.json` 被忽略。
4. **备份 `--run` 不存在**：脚本只认 `backup.main.enabled=1`；LuCI 可用但 CLI 需先启用。
5. **aria2 默认目录** `/mnt/sda1/aria2` 不存在会启动失败。

## 待完成

- F/G 执行结果回填。
- **已完成**：新构建 `47027536495` 复测通过（`uv_run=1`、网页终端执行命令成功），已发布 `v1.0.1` 并设为 Latest；`v1.0.0` 标注已知问题。

### 补测：深度内部（最终固件）

- Samba4：smbd running、`192.168.1.1:445` LISTEN、share 可配置；无 smbclient（host 代理已停，无法 apk），实际读写未验证 → PARTIAL。
- UPnP：启用后 miniupnpd running、`:5351`/`:5000` 监听；SOAP 控制 URL 未从 rootDesc.xml 取到（路径可能非标准），映射未实际测试 → PARTIAL。
- nlbwmon：进程运行；数据库目录空（未触发采集），统计正确性未验证 → PARTIAL。
- hd-idle：默认 disabled（`enabled=0`），进程未启动；属设计选择 → OK。
- 吞吐：`wget` 20 MB 来自 host HTTP server 耗时 2 秒（约 10 MB/s over slirp），真实双 WAN 吞吐需真机。
- 24h 长稳：进行中（当前 6/288 check，全部 nat=OK、fatal=0）。
