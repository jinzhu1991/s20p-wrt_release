> 2026-12-05 起固件只保留单 WAN，mwan3/wanb 相关测试为历史记录；新固件验收请以 `docs/NEXT_BUILD.md` 和 `BUILD_CHECKLIST.md` 为准。

# S20P-WIFI-YES 验证记录

更新时间：2026-12-02

## 1. 已完成构建

| 阶段 | Run / Release | 状态 |
|---|---|---|
| 首版线上固件 | `46680469548` | success，Artifact 195 MB |
| DDNS 补齐版 | `46771621075` / release `26.12.02_07.58.57_S20P-WIFI-YES` | success |
| 最终整合版 | 待构建 | 本地 13+ 提交尚未发布 |

最终整合版包含：pon feed 修复、ttyd lws5 补丁、LuCI 首页 Unix socket + TCP 回退、固件更新入口、SmartDNS 默认上游、wanb 路由 hotplug、备份与恢复、OpenClash 内置 mihomo、安全加固。

## 2. APK / 真机修复

- `mwan3-3.6.12-r1.apk`、`luci-app-mwan3.apk` 已编译并安装真机，`apk upgrade --simulate` 通过。
- 真机 wanb 掉线根因：
  1. `macvlan1` 手工创建，重启丢失；
  2. PPPoE 路由无 `via`，hotplug 取不到网关，mwan3 表为空。
- 修复：持久化 `config device macvlan1` + hotplug 网关 fallback。
- 结果：`wan online`、`wanb online`、`balanced`、`table 3 default via WAN_GATEWAY dev pppoe-wanb`。

## 3. 模拟器验证

### 网络与服务

- LuCI：200
- 网络：10/10（LAN、DHCP、DNS、NAT、mwan3 双 WAN、切换/恢复）+ DNAT 通过
- 服务：12 PASS / 1 FAIL（ttyd 已修）/ 1 SKIP（OpenClash 内核已补）
- 73 个 LuCI 页面全部 200
- 10 分钟稳定性：20/20 NAT 探测，0 致命日志

### ttyd

- 补丁：`lws_service` → `uv_run(server->loop, UV_RUN_DEFAULT)`
- SDK 交叉编译出 `.23` ABI 的 apk 并安装到模拟器
- 进程常驻、<ttyd-port> LISTEN、HTTP 200
- 浏览器登录并执行 `echo TTYD_LOGIN_OK > /tmp/ttyd_login_ok`，文件写出成功

### LuCI 首页

- `istore_backend.lua` 从 TCP 3038 改为 Unix socket，并保留 TCP 回退
- launcher / network / disk / docker / device list API 全 200

### SmartDNS / OpenClash / Docker

- SmartDNS：补默认上游后 `nslookup` 正常
- OpenClash：内置 mihomo 后启动正常；用宿主 mihomo 作上游，`curl -x http://127.0.0.1:7890 https://www.google.com` 经 OpenClash 返回 200
- Docker：配代理后可 `docker pull nginx:alpine`；data-root 放 ext4 后 `docker run -p 8088:<http-port>` 成功，curl 200，卷挂载可读
- Docker 注意：vfat U 盘不支持 symlink，overlay 根目录空间不足；需 ext4 data-root

### 备份/恢复

- 单份备份约 **74 KB**
- `--check` 与 `sha256sum -c` 通过
- 排除项若删掉 `etc/config/network`，备份失败
- 同板 package restore 实测安装 `tree` 成功
- 伪造 board metadata 时拒绝恢复
- LuCI 页面：保存、立即备份、列表、恢复、CSRF；无 token POST → 403

### 默认安全

- ttyd 新装默认关闭（`91-ttyd-enable` 在没有显式配置时写 `enable=0`）
- 恢复包默认只恢复配置；勾选后才恢复软件，且同板同架构才允许
- 备份不加密（按要求），但页面提示包含 DDNS/Wi-Fi 等凭据

## 4. 网络拓扑与隔离

```text
宿主机 LAN HOST_LAN_IP/24  ← 不桥接、不通 ARP
QEMU WAN slirp: guest eth1 10.0.2.15，网关 10.0.2.2
QEMU LAN slirp: guest br-lan 192.168.1.1，端口只绑定 127.0.0.1
Tailnet 入口：宿主侧 Python 代理监听 TAILSCALE_HOST_IP:{28080,28443,28022,...}
```

guest 内还有 egress guard，禁止 WAN 出站到 `192.168/16`、`172.16/12`、`100.64/10`、`169.254/16`。


### 6. 构建等待期间补充测试

- 多客户端 mwan3 分流：两个 LAN 客户端、sticky=0、offload=0，向公网发流后策略计数 `0x100=182 packets`、`0x200=132 packets`，conntrack `mark=256/512` 各 12 条；证明 balanced 在多来源下分流正常。测试后恢复 sticky=1 / offload=1。
- IPv6：模拟器 odhcpd running，但 slirp 无真实 DHCPv6-PD，仅 `fec0::/64` 默认路由，无全局地址，ping6 公网失败；列为模拟器限制，真机需测。
- iStore：`/cgi-bin/luci/admin/store/` 200，软件列表可见，无 <ipsec-port>/读取失败；未做界面安装（已用 apk/package restore 验证包管理）。


### 7. 新增问题
- **运行时切换注意**：仅改 UCI 后 `fw4 reload` 不会移除已存在的 `flow add @ft` / `flow add @fb` 规则；必须用 `/etc/init.d/firewall restart`（实测 count 从 2 → 0）。uci-default 在早于 firewall 启动的阶段运行，因此新装固件首次启动即为 0/0 且无 flow 规则。
与修订（2026-12-02 晚间）

- **发现问题**：上游 firewall 默认 `flow_offloading=1` / `flow_offloading_hw=1`，但 NAT1（fullconenat-sonic）与 mwan3 策略路由与此互斥；README 声称默认全关，实际未落实。S20P 设备目录缺少关闭脚本（仅有 velocloud 设备有）。
- **修订**：新增 `wrt_core/files/S20P-WIFI-YES/etc/uci-defaults/93-firewall-offload-off`，首次启动设 0/0，升级时保留用户显式设定；文件可执行位 755。
- **验证**：模拟器 `BEFORE=1 → sh script → AFTER=0`，`fw4 reload` 成功。
- **注意**：当前构建 `46885576714` 早于该提交，需在构建完成后再触发一次最终构建。


### 8. UI 交互回归（2026-12-02 晚间）

- iStore 四个标签页（已安装/全部软件/手动安装/维护）均可点击加载，无 <ipsec-port>；后端 Unix socket 修复有效。
- 定时备份页 200，表单与 CSRF token 齐全。
- quickstart 首页 `备份与更新` 磁贴 href 为 `/cgi-bin/luci/admin/system/flash`；所有卡片 API 返回 200，页面约 9 秒渲染完成。
- `flow_offloading` 运行时切换需 `/etc/init.d/firewall restart`（`fw4 reload` 不移除旧 flow 规则）；首次启动 uci-default 在 firewall 之前，不受影响。
- wanb hotplug 脚本动态发现 mwan3 表号，模拟器下表 2 正确；本固件 mwan3 用动态表而非固定表 3。

## 5. 待真机验证

1. 完整刷写与回滚（GPT / factory / MAC / Docker 数据）
2. Wi-Fi 射频、WED、MTK PPE/HNAT
3. FullCone 任意源行为（需两个不同公网源）
4. mwan3 比例负载（多客户端/多目的）与长期故障切换
5. IPv6 全链路、IPTV 组播
6. Tailscale 登录、OpenClash 真实订阅

模拟器无法覆盖上述硬件/公网条件；通过模拟器不等于真机刷机完成。


## 9. 最终构建与产物验证（2026-12-03）

- 构建 `46892762640`：success，checkout `564b055`（含 `52f2ef9`）。
- manifest：`all required packages present`，mwan3 3.6.12-r1、mihomo-meta 1.19.34、fullconenat-sonic 20261116-r1。
- 干净 s20p eMMC 启动：LuCI 200；默认 `offload=0/0`、`fullcone=1`、`flow add=0`、`ttyd=0`、`smartdns=0` + 2 上游、mihomo 内核/软链、备份脚本/页面、wanb hotplug 就位。
- `93-firewall-offload-off` 首启执行后自删（`offload_hook=no` 是预期）。
- 内部：fullcone nft 2 条、mwan3 chain 141、Mihomo Meta v1.19.34、DNS 4 条 CNAME、baidu HTTP_OK、致命日志 0。
- mwan3 默认接口 disabled（双 WAN 需用户配置）；手工配置后 hotplug 写表 3 默认路由，wanb 达到 online。
- 模拟器限制：slirp 不支持公网 ICMP，wan 跟踪离线；`1.1.1.1` wget 重定向失败为 BusyBox 行为；宿主 guard 屏蔽 google。

## 补充测试（2026-12-03，最终固件模拟器）

| 用例 | 结果 | 证据 |
|---|---|---|
| 系统设置（主机名/时区/NTP） | PASS | `hostname=S20P-TEST`、`timezone=Asia/Shanghai`、`ntp=ntp.aliyun.com` |
| 静态 DHCP 租约 + 100 客户端 | PASS | 101 个 host section，dnsmasq running、:67 LISTEN；压力数据已清理 |
| UPnP | PASS（需启用） | 默认 `enabled=0`；启用后 miniupnpd running、:5351 LISTEN |
| Samba4 | PASS | share 写入，smbd 3 进程，:445 LISTEN（smbclient 未装，未做读写） |
| aria2 RPC | PASS（需启用） | 默认 `enabled=0`；需先创建 `/mnt/sda1/aria2`，启用后 RPC 返回 aria2 1.37.0 |
| taskplan 定时执行 | PASS | `stime`+`stype=12`+customscript 写入 crontab，1 分钟后 `/tmp/taskplan-ok` 有内容 |
| frps | PASS | 进程存在，:::7000 LISTEN |
| DDNS 取址 | PASS | `get_v4.sh` 返回 `10.0.2.15`；v6 空（slirp 无 IPv6，预期） |

新增发现：

- UPnP、aria2、taskplan 默认均为 disabled（设计选择，非缺陷）。
- aria2 默认下载目录 `/mnt/sda1/aria2` 若不存在会启动失败（日志 `Please create download dir first.`），需在真机预建或改 UCI。
- DDNS 默认配置为示例值 `yourhost.example.com` / `dyndns.org`，真实更新需用户填写。

日志：`/tmp/opencode/supplement_tests.log`、`/tmp/opencode/fixup.log`。

### 补测：OpenClash 控制器与非法输入（最终固件）

- OpenClash 默认关闭；配置文件须放 `/etc/openclash/config/<名称>.yaml`（仅放 `/etc/openclash/config.yaml` 不启动）。
- 启用后控制器 API：`/version` `/proxies` `/rules` 均 200；`mihomo Meta v1.19.34`、9 个代理、1 条规则；secret 由 OpenClash 重写为 `Zsfocu4I`，API 调用需用生成后的 secret。
- 非法 IP：`fw4 check` 报告 `specifies invalid value '999.1.1.1'` 并 `skipped due to invalid options`，规则不生效，ruleset 仍通过；LuCI cbi-dropdown 无头操作被 modal overlay 遮挡，UI 层标 SKIP。

### 补测：aria2 真实任务（最终固件）

- 先创建 `/mnt/sda1/aria2` 并启用 aria2（默认 disabled）。
- 通过 RPC `aria2.addUri` 从宿主本地 HTTP 服务下载 `index.html`（16 B）与 `big.bin`（20 MB）到 `/mnt/sda1/aria2/`。
- 完整性：`md5sum` 客户端 `44df3b6af7fe55ed0934042017bc4f0f` 与宿主一致；`aria2.tellStopped` 显示 errorCode=0。
- 结论：aria2 真实下载链路 PASS；注意默认下载目录不存在会导致启动失败。

### 重要更正：ttyd 修复未进入固件（2026-12-03）

- 之前的"ttyd PASS"来自 SDK 手工编译并安装的 apk，**不是固件构建产物**。
- 最终固件 `46892762640` 的 `/usr/bin/ttyd` **不含 `uv_run`**，启用后日志出现 `Listening on port: <ttyd-port>` 随即 `lws_context_destroy` 退出（lws 5.1 bug 复现）。
- 根因：`target_fixes.sh` 尝试 patch `feeds/packages/utils/ttyd/src/server.c`，但 OpenWrt 把源码解压到 `build_dir`，该文件不存在，补丁被静默跳过。
- 修订：改为把补丁安装到 `feeds/packages/utils/ttyd/patches/999-ttyd-lws51-uv-run.patch`，由 OpenWrt prepare 阶段应用；已模拟验证补丁可干净应用到 ttyd 1.7.7。
- 新构建：`47027536495`（进行中）。发布版 `v1.0.0` 的 ttyd 功能不可用，待新构建验证后应发布 `v1.0.1`。

## 10. v1.0.1（ttyd 修复版）验证

- 构建 `47027536495` success，checkout `aa9f8b3`。
- 干净 s20p eMMC 启动：LuCI 200、`offload=0/0`、`fullcone=1`、`flow add=0`、smartdns 2 上游、mihomo 内核/软链、备份脚本/页面、wanb hook。
- **ttyd**：`strings /usr/bin/ttyd | grep -c uv_run` = 1；启用后进程运行、<ttyd-port> 监听、HTTP 200；网页登录（root/空密码）执行 `echo TTYD_OK > /tmp/ttyd_ok` 成功。
- 出网 baidu HTTP_OK；DNS 3 条 CNAME；致命日志 0；快速稳定性 10/10。
- Release `v1.0.1` 已发布并设为 Latest，含 SHA256SUMS。

## 11. D7/D8 验证（2026-12-03）

- 配置保留升级（sysupgrade 不 -n）：marker `UPGRADE-KEEP` + `KEEP-MARKER` 规则 + offload 0/0 + ttyd_uv_run=1 + LuCI 200 全部保留。
- 断电模拟（kill QEMU 中途，未 sync）：未同步数据丢失（预期），ext4 无 corruption，服务正常启动、fatal=0。

## 12. 24h 长稳（进行中）

- 每 5 分钟 NAT 探测 + 致命日志 + 内存 + SSH 进程，日志 `emu_test_report/stability24h.log`。
- 当前 6/288 check，全部 nat=OK、fatal=0。

### 13. 深度内部补测（2026-12-03）

- Samba4：smbd running、`192.168.1.1:445` LISTEN；无 smbclient，实际读写未验证。
- UPnP：启用后 miniupnpd running、`:5351`/`:5000` 监听；SOAP 控制 URL 未取到，映射未测。
- nlbwmon：进程运行，数据库未生成（未触发采集）。
- hd-idle：默认 disabled，进程未启动。
- 吞吐：wget 20 MB 耗时 2 秒（约 10 MB/s over slirp）。
- 24h 长稳进行中（6/288，全部 nat=OK、fatal=0）。
