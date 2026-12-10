# 真机刷机记录（v1.1.0 / 2026-12-08）

## 目标镜像

- 版本：`v1.1.0`
- 默认 LAN：`192.168.100.1/24`
- SHA256：`fb7ac9f4b5bddd59f84befdb95ec5570b65202d700957d12565ebf683d1dac2d`
- 构建：`2026-12-08 21:21:47 CST`，git `73c2692`
- 文件：`immortalwrt-mediatek-filogic-supergateway_s20p-squashfs-sysupgrade.bin`

## 刷机前基线（2026-12-08 20:45）

| 项目 | 现状 |
|---|---|
| 固件 | ImmortalWRT SNAPSHOT `r0-2800922`，无 `s20p-version` |
| 管理地址 | LAN `192.168.100.1/24`，Tailscale `100.99.99.1` |
| WAN | PPPoE（`network.wan.proto=pppoe`） |
| Tailscale | Running，`accept_routes=1`、`enable_relay=1`、`relay_server_port=41061`、`dns_mode=magicdns` |
| frps | 0.70.1，`bind_port=<frp-port>`、`bind_udp_port=<frp-p2p-port>`、dashboard `<frps-dashboard-port>`、token、TLS force |
| ttyd | `enable=1`，`rendererType=dom` |
| OpenClash | `enable=1`，`fake-ip`，`proxy_mode=rule` |
| 存储 | `/opt` ext4 111.4G（已用 913.7M）；`/mnt/sd` ext4 457.4G（可用 420G） |
| 服务 | tailscale/frps/ttyd/dockerd/samba4 均 running |

## 刷机前备份

位置：真机 `/mnt/sd/s20p-backup-20261208-pre-v1100/pre-flash/`

- `gpt-backup.bin`、`gpt-layout.txt`
- `mmcblk0p1.bin` ~ `mmcblk0p5-rootfs.bin`（p5 为 512MB rootfs 原始备份）
- `mmcblk0boot0.bin`、`mmcblk0boot1.bin`
- `sysupgrade-backup.tar.gz`（配置）
- `etc-root.tar.gz`（`/etc` + `/root` 原始副本）
- `opt-full.tar.gz`（`/opt` 全量，含 Docker、IPTV、ysp）
- `board.json`、`partitions.txt`、`ip-link.txt`、`ip-addr.txt`
- `SHA256SUMS`

宿主机离线副本：`/home/rd203/s20p-backups/20261208-pre-v1100/pre-flash/`

补充确认：

- 真机 `/lib/upgrade/keep.d/luci-app-openclash` 和 `keep.d/tailscale` 存在，`sysupgrade -l` 已包含 `/etc/openclash`、`/etc/config/openclash`、`/etc/tailscale`；OpenClash 订阅/规则和 Tailscale state 会保留。
- 真机 `/etc/sysupgrade.conf` 已包含 `/etc/notify.conf`，因此这台真机升级到 v1.1.0 不会触发 R3 里的旧版 notify 丢失问题；仍建议刷后核对 Webhook。
- `/opt` 是独立 ext4 分区，sysupgrade 不会清空；`opt-full.tar.gz` 是额外保险。

## 远程刷机的连接风险与回退

当前到真机的 SSH 只走 Tailscale `100.99.99.1`，刷机重启后必然断开。不能假设它一定自动回来，必须先准备第二条管理通道。

- **备用通道：DDNSTO LuCI**。真机 DDNSTO 已 connected，接入域名见设备 DDNSTO 页面（本机实测路径为 `https://<DDNSTO接入域名>/cgi-bin/luci/`），登录后管理页 200。它独立于 Tailscale，但依赖 WAN/PPPoE 和 DDNSTO 服务；`/etc/config/ddnsto` 在保留清单内。
- **本机位置**：本机在 `192.168.5.19/24`，不在真机 LAN `192.168.100.0/24`，无法直连 `192.168.100.1`。最终兜底需要现场设备、同 LAN 主机或串口。
- **刷机前演练**：建议先重启真机一次（不刷机），验证 Tailscale 和 DDNSTO 都能自动恢复；确认后再刷。
- **Tailscale 没回来时**：用 DDNSTO LuCI 登录，在“计划任务”加一次性命令（如 `sleep 60; /etc/init.d/tailscale restart`），或“备份/刷机”恢复 `sysupgrade-backup.tar.gz`。
- **DDNSTO 也不通时**：只能现场 LAN/串口；用本备份的 p1–p5、boot0/1 和 `opt-full.tar.gz` 恢复。

已确认的保留项（真机 `sysupgrade -l`）：

- `/etc/config/network`（PPPoE）、`/etc/config/tailscale`、`/etc/tailscale/tailscaled.state`
- `/etc/config/ddnsto`、`/etc/rc.d/S99ddnsto`
- `/etc/config/frps`、`/etc/config/ttyd`、`/etc/config/openclash`、`/etc/openclash/*`
- `/etc/notify.conf`、`/etc/sysupgrade.conf`
- `/opt` 为独立 ext4，sysupgrade 不清空

## 刷机命令

```sh
# 1. 上传镜像到 /mnt/sd
# 2. 校验
sha256sum /mnt/sd/fw-S20P-v1.1.0-fb7ac9f4.bin
# 期望 fb7ac9f4b5bddd59f84befdb95ec5570b65202d700957d12565ebf683d1dac2d

# 3. 保留配置刷机
sysupgrade -k /mnt/sd/fw-S20P-v1.1.0-fb7ac9f4.bin
```

注意：

- stage2 写入至少等待 **120 秒**，不要提前断电或强制重启。
- 刷机过程中不要拔 U 盘、不要断电。
- 刷完后先 `s20p-version` 核对版本，再验证服务。

## 刷机后验收清单

1. `s20p-version`：`VERSION=v1.1.0`、`GIT_COMMIT=73c2692`
2. `DISTRIB_DESCRIPTION='S20P v1.1.0 (2026-12-08 21:21:47 CST, git 73c2692)'`
3. Tailscale：Running、`100.99.99.1`、RouteAll、relay 41061
4. frps：running，<frp-port>/<frp-p2p-port>/<frps-dashboard-port> 监听，INI 中 `transport.tls.force = true`
5. ttyd：`enable=1` 自动启动，<ttyd-port> 监听
6. OpenClash：`enable=1`，启动后 `openclash-include` 文件存在、`fw4 check` 无 unreachable
7. 通知：`/etc/notify.conf` 是否保留；若为空需重填 Webhook
8. 备份：`router-backup` v3 可运行；目标盘空间分级正确
9. LuCI：登录、关键页面 200，版本信息正确

## 从电脑恢复（备份/恢复功能已实现）

结论先行：**备份 v3 + 一键恢复已实现并实测可用**，不是纸面功能。

- 备份：`router-backup`（周期/内容/保留/位置/锁/空间分级）+ LuCI 页面
- 恢复：`router-restore --check/--full/--data/--packages` + LuCI“同时恢复数据”
- 已实测：模拟器备份→篡改→`--full` 恢复并重启；`--data` 不重启恢复；L0-03 升级模拟保留 Tailscale/frp/ttyd；截断包拒绝、stale 锁自愈、空间分级拒绝

真机专用恢复包（旧固件备份已转换成 v3 格式）：

```
/mnt/sd/s20p-backup-20261208-pre-v1100/pre-flash/config-OWRT-20261208-v3.tar.gz
/mnt/sd/s20p-backup-20261208-pre-v1100/pre-flash/config-OWRT-20261208-v3.tar.gz.sha256
```

内含：`s20p-backup.manifest`（MODE=mixed, DATA_PATHS=opt）、全部 `/etc/config/*`、`/etc/tailscale/tailscaled.state`、`/etc/notify.conf`、`/opt` 全量。

### 情形 1：刷完 Tailscale 已回来（期望路径）

```sh
# 电脑上先校验证书包
cd /home/rd203/s20p-backups/20261208-pre-v1100/pre-flash
sha256sum -c config-OWRT-20261208-v3.tar.gz.sha256

# 传回路由器 U 盘
scp config-OWRT-20261208-v3.tar.gz* root@100.99.99.1:/mnt/sd/

# SSH 登录后恢复
ssh root@100.99.99.1
cd /mnt/sd && sha256sum -c config-OWRT-20261208-v3.tar.gz.sha256
/usr/sbin/router-restore --check /mnt/sd/config-OWRT-20261208-v3.tar.gz
/usr/sbin/router-restore --full /mnt/sd/config-OWRT-20261208-v3.tar.gz
```

`--full` 会：停 Docker/Samba/aria2 → 解包 `/opt` → `sysupgrade -r` 恢复全部配置（含 Tailscale state、frps、ttyd、网络）→ 5 秒倒计时重启。

### 情形 2：只恢复数据，不动配置

```sh
/usr/sbin/router-restore --data /mnt/sd/config-OWRT-20261208-v3.tar.gz
```

只解包 `/opt`，不重启，服务会自动拉起。

### 情形 3：Tailscale 没回来

按顺序尝试，不要上来就拆机刷分区：

1. **DDNSTO LuCI**（需要机主本人微信扫码）：登录后进 LuCI，在“定时备份”页把 U 盘里的 v3 包加入列表并勾选“同时恢复数据”，或在“备份与更新”上传恢复。
2. **同 LAN 电脑直连**：`ssh root@192.168.100.1`，然后执行情形 1 的恢复命令。
3. **串口/U-Boot**：仅当前两条都不通才用，恢复 `p1–p5`/`boot0/1` 原始分区。

注意：DDNSTO 的 200 只是页面可达，扫码授权必须机主本人完成，助手不能代替登录。

### 刷完验收

```sh
s20p-version
cat /etc/openwrt_release
uci show tailscale | grep -E 'service_enabled|accept_routes|relay'
tailscale status
cat /var/etc/frps.ini
/etc/init.d/ttyd status
/usr/sbin/router-backup status
```

## 回滚

- 优先使用旧固件的 sysupgrade 镜像（如有）。
- 紧急情况下用 `p1–p5` 原始分区和 boot0/1 备份恢复；该操作需要 U-Boot/串口或有把握的维护窗口，不在普通 LuCI 中执行。
- `/opt` 数据可用 `opt-full.tar.gz` 解包恢复。
