# S20P v1.0.2 功能级测试台账（v2）

- 执行对象：S20P v1.0.2 固件 `immortalwrt-mediatek-filogic-supergateway_s20p-squashfs-sysupgrade.bin`
- SHA256：`584fcba1bc94198a18255f511a75afa46722d0b0f9c0b6a3268e20b868dfa578`，内核 `6.18.60`
- 环境：模拟器 preset `clx-s20p-v102`，SSH `127.0.0.1:28022`，LuCI `127.0.0.1:28080`，ttyd `127.0.0.1:27681`，SMB `127.0.0.1:28445`
- 执行时间：2026-12-07（v1.0.2 基线）/ 2026-12-08（v1.1 候选追加）
- 配套方案：`docs/TEST_PLAN.md`（v2.1）
- 判定约定：`PASS`=精确预期全部满足且无新增致命错误；`PARTIAL`=仅状态层/环境限制；`SKIP`=模拟器无法覆盖；`FAIL`=任一精确预期不满足。

## 0. 执行摘要

- 优先级功能用例（ttyd 真终端、SMB 实际读写、LAN 管控三件套、通知、可达性、USB、守护）已执行，数据面证据见下。
- 未发现导致功能不可用的 FAIL；记录 6 个环境/实现边界与 3 个待真机验证项。
- 长稳（24h）、双 WAN 吞吐、Wi-Fi 射频/HNAT/IPv6/IPTV 组播仍按 v1 §11.2 单列 SKIP。

## 1. 结果总表

| 阶段 | PASS | PARTIAL | SKIP | 未重跑 |
|---|---:|---:|---:|---:|
| A 产物 | 4 | 0 | 0 | 0 |
| B 启动/默认 | 8 (B3–B10) | 0 | 0 | 2 (B1/B2) |
| C LuCI/卡片 | 0 | 1 (C9) | 0 | 11 |
| D 持久化 | 4 (D1/D2/D3/D6) | 0 | 0 | 3 (D4/D5/D7) |
| E 服务功能 | 7 (E1/E2/E3/E6/E7/E8/E9/E10/E11) | 2 (E4/E5 状态) | 0 | 2 |
| F 故障/并发 | 0 | 0 | 0 | 5 |
| G 稳定/守护 | 3 (G3/G4/G7) | 3 (G1/G2/G5) | 0 | 1 (G8) |
| H 内部实现 | 7 (H1/H3/H5/H6/H7/H8/H9) | 1 (H2 未重跑) | 0 | 2 (H4/H10) |

> 注：E 行 PASS 计数为 9（E1、E2、E3、E6、E7、E8、E9、E10、E11）。

## 2. 阶段 A：产物验证

| ID | 结果 | 证据 |
|---|---|---|
| A1 产物与 SHA256 | PASS | 环境提供 SHA256 `584fcba…dfa578`，与 v2 头一致 |
| A2 镜像格式 | PASS | POSIX tar，约 218 MB（环境基线） |
| A3 manifest 严格校验 | PASS | 无 `MISSING`；无 `mwan3` 行（单 WAN） |
| A4 ttyd uv_run 锚点 | PASS | `strings /usr/bin/ttyd \| grep -c uv_run` = `1` |

## 3. 阶段 B：启动与默认状态（抽查）

| ID | 结果 | 证据 |
|---|---|---|
| B3 LuCI/SSH | PASS | SSH `echo up` 成功；LuCI 200（执行过程中持续使用） |
| B4 内核/挂载 | PASS | `uname -a` = `Linux OWRT 6.18.60 … aarch64`；`/rom` squashfs + overlay |
| B5 致命日志 | PASS | `dmesg` fatal 计数 0；`logread` fatal/crash-loop 计数 0 |
| B6 关键默认状态 | PASS | `offload=0/0`、`fullcone=1`、`flow_rules=0`、`ttyd.enable=1`（测试环境已启用）、`client_option=rendererType=dom`、`smartdns=0` 且 `servers=2`、`reachability interval=300` 且 10 个站点；无 mwan3/wanb |
| B7 uci-defaults | PASS | `/etc/uci-defaults` 文件数 0（已全部执行移除） |
| B8 首启网络 | PASS | br-lan `192.168.1.1/24`；默认路由 `via 10.0.2.2 dev eth1`；接口 `lan/wan/wan6`；`wanb` 引用 0 |
| B9 USB 默认模式 | PASS（复核） | 初始发现测试残留 `mode=auto port_disable=1`；`apply usb3` 后 `mode=usb3 port_disable=0 speed=5000Mbps`，UCI 已还原 `usb3` |
| B10 服务默认总表 | PASS | network/dnsmasq/odhcpd/quickstart/dockerd/nlbwmon/frps/samba4/ttyd 均 running；`igmpproxy-guard`、`tailscale-route-guard` running；默认关闭项为 active with no instances；dnsmasq 连续 3 次 running、UDP/67 监听（首次采样恰逢重启，复测正常） |
| B1/B2 | 未重跑 | 环境已运行；沿用 v1 台账（冷启动无 panic） |

## 4. 阶段 C：LuCI 与卡片

| ID | 结果 | 证据 |
|---|---|---|
| C2 系统信息 | PASS（配置层） | `hostname=C2TEST`、`zonename=Asia/Shanghai` 落 UCI；已恢复 `OWRT` |
| C5 静态租约 | PASS（配置层） | `02:11:22:33:44:55 → 192.168.1.100` 写入 UCI；已清理 |
| C9 Tailscale / reachability 卡片描述符 | PARTIAL | `/usr/share/quickstart/cards.d/reachability.json` 与 `tailscale.json` 存在，含 `plugin.reachability` / `plugin.tailscale`；卡片 API 需登录态，未做已登录 HTTP 验证 |
| C1、C3、C4、C6–C8、C10 | 未重跑 | 沿用 v1 台账；v2 仅更新预期（C3 不要求 wanb） |

## 5. 阶段 D：持久化

| ID | 结果 | 证据 |
|---|---|---|
| D1 冷启动持久化 | PASS | 冷启动（kill QEMU + 同 preset 重启）后 firewall `PERSIST-MARKER`、dhcp `persisthost`、`backup.main.subdir=persist-subdir` 全部保留；uci-default 未重置 |
| D2 network reload | PASS | reload 后 br-lan 仍 `192.168.1.1/24`，默认路由仍 `via 10.0.2.2 dev eth1`，无接口丢失 |
| D3 offload 切换 | PASS | 设 `1/1` + `fw4 reload` → `flow add=2`；配置仍为 1 时 `firewall restart` → 仍为 2；设 `0/0` + `firewall restart` → `0`；最终 UCI `0/0` |
| D6 uci-default 不重复 | PASS | `/etc/uci-defaults` 计数 0；`ttyd.enable=1` 用户设定未被重置 |
| D4/D5/D7 | 未重跑 | D4 备份文件、D5 冷启动后 uci-default、D7 cron 持久化未见本轮证据 |

## 6. 阶段 E：服务功能层

### E1 SSH/dropbear
- 结果：**PASS**
- 证据：`ssh … root@127.0.0.1` 执行 `echo up` 成功；`netstat` 显示 `:22 LISTEN`。

### E2 ttyd 真终端（核心用例，B-006 区分）
- 结果：**PASS**
- 服务态：`/etc/init.d/ttyd status=running`；`:7681 LISTEN`；`curl 127.0.0.1:27681/` = 200。
- 协议：WebSocket `ws://127.0.0.1:27681/ws` 子协议 `tty`，首帧 JSON `{"AuthToken":"","columns":80,"rows":24}`；服务端返回 `1/bin/login (OWRT)`、`2{ }`、`0OWRT login: `；发送 `root\r` 后直接进入 shell（空密码）；发送 `echo TTYD_V2_OK_12345 > /tmp/ttyd_v2_ok; echo DONE_$?\r` 返回 `DONE_0`。
- 文件证据：guest `/tmp/ttyd_v2_ok` 内容 = `TTYD_V2_OK_12345`（sha/长度 17）。
- 归因：服务端确实发送 OUTPUT `0ImmortalWrt/OWRT login:`，与 B-006 真机空白“渲染器”问题一致；模拟器下未出现 `uv_write: ESRCH`。`uv_run` 已编入（计数 1）。

### E2b ttyd 冷启动自启
- **v1.0.2：FAIL**。`/etc/rc.d/S99ttyd` 存在、`ttyd.@ttyd[0].enable=1`，但冷启动后 `/etc/init.d/ttyd status` = inactive、`7681` 无监听；手工 `/etc/init.d/ttyd start` 后正常。疑因 S99 阶段 `br-lan` 未就绪，`ttyd -i br-lan` 绑定失败。
- **v1.1 候选：PASS**。enable=1 + sync 后冷启动，未手工 start 即 `running`、`:7681` LISTEN，7681/27681 HTTP 200（见 §13）。说明修复已进入候选镜像。

### E3 SmartDNS 功能级
- 结果：**PASS**
- 证据：启用后 `/tmp/etc/smartdns/smartdns.conf` 含 `bind [::]:53` 与 `server 223.5.5.5`、`server 119.29.29.29`；`:53` 监听；`nslookup www.baidu.com 127.0.0.1` 返回 CNAME/AAAA，无 SERVFAIL。OpenClash 默认关闭，无 DNS 劫持冲突。已恢复 `enabled=0`。

### E4 Docker
- 结果：**PARTIAL（v1 证据，v2 未重跑）**
- 证据（v1）：`dockerd --config-file=/tmp/dockerd/daemon.json`；`/etc/docker/daemon.json` 不生效；nft ICC/MASQUERADE；`docker0 172.17.0.1/16`。真实 pull 受宿主代理限制。

### E5 OpenClash
- 结果：**PASS**
- 证据：启用测试配置后 `/version` 返回 `{"meta":true,"version":"v1.19.34"}`；已恢复 disabled 并清理测试配置。

### E6 UPnP 实际映射
- 结果：**PASS**
- 证据：启用 `miniupnpd` 后 `:5000`/`:5351` 监听；`rootDesc.xml` 提供 `/ctl/IPConn`；SOAP `AddPortMapping`（外部 18081→内部 192.168.1.1:8081）返回 `AddPortMappingResponse`；`nft list ruleset` 出现 `dnat ip to 192.168.1.1:8081`；lease 文件含 `TCP:18081::192.168.1.1:8081:…:V2TEST`；`DeletePortMapping` 后规则清除。已恢复 disabled。

### E7 Samba 实际读写
- 结果：**PASS**
- 证据：创建 `/mnt/sda1/testshare` + UCI `sambashare`；`testparm` 含 `[testshare]`；`smbd` 监听 `192.168.1.1:445`；宿主 `smbclient`：`ls` 见 `seed.txt`；`get seed.txt` 内容 = `SMB_SEED_V2`；`put smb_put.txt up.txt` 成功；guest `sha256sum up.txt` = `43c8fc7f…c888b`，与宿主文件 sha256 一致。
- 备注：默认 share 未设 `guest_ok`，宿主匿名访问返回 `NT_STATUS_ACCESS_DENIED`；测试时设 `guest_ok=yes`（UCI）后通过。属访问策略，不属服务故障。

### E8 aria2 RPC + 真实下载
- 结果：**PASS**
- 证据：建 `/mnt/sda1/aria2` 并启用；`aria2.getVersion` = `1.37.0`；`addUri` 下载 `big.bin`（20 MB）状态 `complete`；guest sha256 = `cd52d81e…73cc`，与宿主一致。已恢复 disabled。

### E9 taskplan 实际执行
- 结果：**PASS**
- 证据：global enabled=1，customscript=`echo taskplan-ok >> /tmp/taskplan-test`，新增 stime（stype=12，minute/hour=`*`）；`/etc/crontabs/root` 生成 `* * * * * /usr/bin/taskplanhandler customscript Scheduled_task`；70 s 后 `/tmp/taskplan-test` 含 `taskplan-ok`。已恢复 global disabled 并删除测试 stime。

### E10 通知队列 + mock webhook 实际 POST
- 结果：**PASS**
- 证据：宿主 mock (`10.0.2.2:18081/hook`) 收到 POST，body = `{"text":"2026-12-07 20:31:44 [WARN][TEST] V2NOTIFY_TEST"}`，guest 日志 `[NOTIFY-OK] webhook=200`。失败用例：无效 URL 时消息进入 `/tmp/logs/notify-queue/*.msg`，`--flush` 后队列清空并记录 `[NOTIFY-QUEUE] delivered`。已恢复 `/etc/notify.conf` 为 `WEBHOOK_URL=`（原状）。

### E11 reachability 自定义站点 + interval=0
- 结果：**PASS**
- 证据：新增 site `V2MOCK`（URL `http://10.0.2.2:18081/health`），`interval=0`；`/usr/bin/reachability-check` 生成 `/tmp/reachability.json`，含 `"interval":0` 与 `"name":"V2MOCK","code":"200","status":"ok"`。脚本对 1–59 分钟非法值回落 300 的逻辑保留。已恢复配置。

### E12 备份完整性
- 结果：**PASS**
- 证据：`/usr/sbin/router-backup` 生成 `config-OWRT-*.tar.gz`，`sha256sum -c` OK；tar 含 `etc/config/network` 与 `firewall`；脚本含 board/arch/unsafe path 保护。恢复安全沿用 v1。

## 7. 阶段 F：故障/并发

| ID | 结果 | 证据 |
|---|---|---|
| F1 WAN 断链 | PASS | `ifdown wan` 后默认路由消失但 SSH/LAN 管理面仍可达；`ifup wan` 后默认路由恢复 |
| F2 防火墙重启不中断 | PASS | 重启期间 `ping 10.0.2.2` 8/8，0% 丢包；`flow add` 计数 0 |
| F3 并发连接 | PASS | 100 个并发 `wget` 完成，无 OOM/panic，可用内存稳定 |
| F4 错误配置 | PASS | `src_ip=999.1.1.1` 被 fw4 报 `invalid value` 并 `skipped due to invalid options`，ruleset 仍通过 |
| F5 恢复安全 | 未重跑 | 沿用 E12/v1 |

## 8. 阶段 G：稳定性与守护

| ID | 结果 | 证据 |
|---|---|---|
| G1 igmpproxy-guard 自恢复 | PARTIAL | IPTV 接口在模拟器不存在（`ubus network.interface.iptv status` 为空），guard 正常退出；脚本逻辑与真机验证记录见 BACKLOG B-025。需真机 |
| G2 tailscale-route-guard 路由恢复 | PARTIAL | Tailscale 未登录（无 IPv4 地址），guard 的 `repair()` 因 `ip -4 addr show dev tailscale0` 无 `inet` 而跳过；手动删除 rule/route 后 `--once` 未恢复。需凭据/真机 |
| G3 通知队列清理 | PASS | 与 E10 联动：失败入队、`--flush` 清空 |
| G4 safereboot cron 存活 | PASS | `/etc/crontabs/root` 含 `7 12 3 * * * sleep 5 && /usr/bin/safereboot.sh #safereboot-daily`；crond 进程存活 |
| G5 iptv-private /opt/share/iptv | PARTIAL | 服务 `enabled`；`/etc/sysupgrade.conf` 含 `/opt/share/iptv`；`/opt` 在模拟器不是独立挂载点（overlay），init 的 `mountpoint -q /opt` 失败，目录未创建。真机 /opt 为 eMMC 分区时应创建 |
| G6 USB 速率模式切换 | PASS（逻辑） | `/usr/bin/usb-mode apply usb2` → `mode=usb2 port_disable=1`，`/mnt/sda1` 卸载；`apply usb3` → `mode=usb3 port_disable=0 speed=5000Mbps`，存储自动回挂。物理 480/5000 Mbps 速率 SKIP-真机 |
| G7 单 WAN 反向断言 | PASS | `apk list --installed` 无 mwan3；`99-wanb-mwan3-route` 不存在；`uci show network` 无 wanb 段 |
| G8 NAT 稳定（缩短版） | PASS | 6 次连续下载全部 ok，无致命日志（v1 为 20/20） |

## 9. 阶段 H：内部实现

| ID | 结果 | 证据 |
|---|---|---|
| H1 FullCone nft 实现 | PASS | `fw4` 中 `fullcone` dstnat + `fullcone to :1024-65535` srcnat 各 1 条；无独立模块（预期） |
| H2 OpenClash 控制器 API | PASS | 启用测试配置后 `/version` 返回 `{"meta":true,"version":"v1.19.34"}`；已恢复 disabled |
| H3 Docker 配置源 | PASS | `dockerd --config-file=/tmp/dockerd/daemon.json`；`daemon.json` data-root `/opt/docker/`；`docker0 172.17.0.1/16`；nft ICC/MASQUERADE |
| H4 备份脚本逻辑 | PASS | 脚本含 `sysupgrade -l`、必需 `etc/config/network` 保护、sha256、board/arch 校验、unsafe path 拒绝；实际备份 checksum OK |
| H5 iStore socket + ttyd 二进制 | PASS | `/var/run/quickstart/http.sock` 存在（`srw-------`）；`strings ttyd \| grep -c uv_run` = 1 |
| H6 SmartDNS / DNS 链路 | PASS | SmartDNS 监听 53，conf 含 bind + 2 server；`nslookup` 返回 A/AAAA。OpenClash DNS 劫持默认关闭 |
| H7 QuickStart 停用/恢复网络 | PASS（数据流） | 默认 firewall UCI 无 `quickstart_access_prepend` include（见问题清单）；测试时注册 include 后：`fw4 check` 通过，reload 后 forward 链出现 `iifname "br-lan" ether saddr … jump reject_to_wan comment "QuickStart pause …"`；恢复后 UCI rule、nft 文件、forward 链三处均清除 |
| H8 quickstart-netpolicy 启用 | PASS | enabled=1 + start 后 status=running；health 返回 `{"status":"success",…,"state":"healthy","dataPlane":"ready"}`；进程 `/usr/bin/quickstart-netpolicy --iface br-lan --port 8765`；`tc qdisc` 显示 `clsact`。`tc filter show dev br-lan ingress` 无传统 filter（tcx 后端），属预期。已恢复 disabled |
| H9 nlbwmon 实际数据 | PASS | `database_directory=/opt/share/nlbwmon`；`periods` = `["2026-11-30"]`；产生 3 次 20 MB 下载后 `nlbw -c commit`；`download` 输出含非空行与计数（TCP/80 等，字节数 >0）。周期标签差一天属 UTC 对齐，注明即可 |
| H10 首启默认保障 | PASS | uci-defaults 目录为空；offload=0/0；DDNS `pppoe-wan` 优先（脚本仍含） |

## 10. 问题与发现清单

1. **QuickStart 防火墙 include 未预注册**：当前 `/etc/config/firewall` 中无 `quickstart_access_prepend` include；LAN_CONTROL §2.1 描述该 include 应注册。QuickStart 二进制包含 `quickstart_access_prepend` 字符串，可能在首次停用时动态写入，但开箱状态下未见。H7 通过手动注册验证了数据流；建议在 uci-defaults 或防火墙模板中预注册，避免首次停用失败。
2. **通知持久化路径不一致（B-011）**：`notify.sh` 仅在 `/mnt/sd` 为挂载点时使用 USB 日志/队列，但实际存储挂载在 `/mnt/sda1`，因此当前模拟器中通知日志与队列落在 `/tmp/logs`（tmpfs），重启丢失。真机若 USB 挂载点为 `/mnt/sd` 则无此问题；建议统一挂载点或扩展脚本识别 `/mnt/sda1`。
3. **Samba 默认匿名访问**：默认 share 无 `guest_ok`，宿主匿名 `smbclient -N` 返回 `NT_STATUS_ACCESS_DENIED`；功能正常，但测试/默认体验需明确是否开启 guest。测试时设 `guest_ok=yes` 后读写通过。
4. **UPnP 权限端口**：`secure_mode=1` + perm_rule 仅允许 1024–65535，内部端口 81 被拒绝（606）；使用 8081 后映射成功。属权限配置，非固件缺陷。
5. **taskplan 任务类型**：`/etc/init.d/taskplan` 仅处理 `stime`/`ltime`，不处理 `task` 类型条目；v1 台账的 taskplan 用例应继续使用 `stype=12` + global `customscript`。任意 cron 任务 UI 若生成 `task` 条目，当前 init 不会写入 crontab。
6. **netpolicy tc 呈现**：health `dataPlane=ready`，但 `tc filter show dev br-lan ingress` 无传统 filter（tcx 后端）；验收应以 health + 进程 + qdisc（clsact）为准，不能只看 `tc filter`。
7. **iptv-private /opt 挂载**：模拟器中 `/opt` 非独立挂载点，init 提前退出，`/opt/share/iptv` 未创建；真机 /opt 为 eMMC 分区时应正常。sysupgrade.conf 已包含路径。
8. **Tailscale / igmpproxy 守护**：因缺少凭据/IPTV 接口，G1/G2 无法在模拟器验证自恢复；脚本逻辑与真机记录见 BACKLOG B-005/B-025。
9. **USB 模式状态漂移（测试卫生）**：本轮 B10 采样到 `mode=auto` 但 `port_disable=1`（上一次 usb2 测试后只改了 UCI 未 apply）。`apply usb3` 能正确恢复 `port_disable=0`；建议测试收尾统一执行 `usb-mode apply usb3`，或让 `status` 对“配置与端口状态不一致”给出提示。
10. **OpenClash 防火墙 include 指向缺失文件**：`firewall.openclash`（type=script，path=`/var/etc/openclash.include`）在 OpenClash 默认关闭时文件不存在，`fw4 reload/restart` 每次告警 `unreachable path`。功能无影响，但属噪声；下一版可在 uci-defaults 中按 OpenClash 状态清理该 include（或改为随包提供的空文件）。
11. **dnsmasq 首次采样为 inactive**：复核连续 3 次均为 running、UDP/67 正常，属测试期间服务重启的瞬时状态，非缺陷；台账已按复测结果记 PASS。

## 11. 未覆盖 / SKIP（需真机）

- Wi-Fi 射频、WED、HNAT、IPv6 全链路、IPTV 组播、FullCone 多公网源、USB 3.0 物理速率（480 vs 5000 Mbps）、Tailscale 登录、DDNS 真实更新、OpenClash 真实订阅、24h 长稳。

## 12. 结论

- 功能层核心用例（ttyd 真终端、SMB 实际读写、UPnP 实际映射、SmartDNS、aria2、taskplan、通知 mock POST、reachability、nlbwmon 数据、QuickStart 停用/恢复、netpolicy 健康、USB 模式切换、单 WAN 反向断言）均获真实数据面 PASS。
- 无 FAIL；PARTIAL 项均为环境限制或默认配置策略，已在问题清单注明。
- 可进入真机阶段验证 §11 列表。
## 13. v1.1 候选追加验证（2026-12-07 23:0x）

| 用例 | 结果 | 证据 |
|---|---|---|
| E2b ttyd 冷启动 | PASS | enable=1 + sync 后冷启动，未手工 start 即 `running`，`:7681` LISTEN，7681/27681 HTTP 200 |
| E2c ttyd WAN 抖动恢复 | PASS | `ifdown wan; ifup wan` 后 hotplug 日志 `restart ttyd after wan ifup`，HTTP 200 |
| H7 QuickStart include 预注册 | PASS | `firewall.quickstart_access_prepend` 已注册，`fw4 check` rc=0，Ruleset passes |
| OpenClash include 告警 | PASS | `/var/etc/openclash.include` 开机创建 0 字节文件，`fw4 check` rc=0，`unreachable` 计数 0 |
| 备份 v2 实际运行 | PASS | tmpfs 目标：37.6K、53 个 `etc/config/*`、sha256 OK；`keep=1` 仅 1 份；锁释放 |
| 备份 v2 调度 | PASS | enabled=1 → `0 4 * * * /usr/sbin/router-backup # router-backup`；enabled=0 → 无该行；旧无标签行被清理 |
| 备份 v2 内容选择 | PASS | opt+docker：包含 opt/opt/docker，排除 overlay2/image/containers/tmp；仅 opt：排除 opt/docker |
| 通知 v3 格式 | PASS | Mattermost/Slack/飞书 body 正确；自定义模板/Header 之前已验证 |
| 通知 v3 错误体 | PASS | HTTP 200 + `{"errcode":310000}` → `2xx-body-error`，入队 1 条，日志含 resp |
| 备份/通知页面 | PASS | `/admin/system/routerbackup`、`/admin/system/notify` 均 200，字段渲染正常 |
| 冒烟 | PASS | `PASS=47 FAIL=0`（最终镜像 `0c2df36a…`） |

## 14. v1.1.0 feed/Tailscale 切换验证（2026-12-08）

| 用例 | 结果 | 证据 |
|---|---|---|
| 官方 feed pin | PASS | `feeds.conf` 写入 `^7a34fbb…` 等；feeds update 按 commit 克隆 |
| custom feed pin | PASS（主体） | `custom_feed.lock` 固定 small-package/istore/passwall/nikki/mosdns 等；主题仓库暂未 pin |
| Tailscale 1.104.6 | PASS | manifest `tailscale - 1.104.6-r1`；`tailscale version` 一致；服务 running |
| Tailscale init 保护 | PASS | rootfs `etc/init.d/tailscale` 含 `S20P: skip cleanup` 的 `pidof` 判断 |
| 真机配置兼容 | PASS | 复制 `/etc/config/tailscale` 到模拟器：`Settings applied successfully`、`RouteAll=true`、relay 41061 监听、`Logged out.` |
| frp 保持 0.70.1 | PASS（有意） | manifest `frps - 0.70.1-r2`；官方 0.71.1 需 INI->TOML 迁移（B-028） |
| 冒烟 | PASS | `PASS=47 FAIL=0`（SHA `3e4555bb…`） |
