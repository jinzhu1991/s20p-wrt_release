# S20P 刷机与回滚手册（最终版）

适用固件：`immortalwrt-mediatek-filogic-supergateway_s20p-squashfs-sysupgrade.bin`
目标设备：CLX S20P / Super Gateway S20P（MT7986A，AX6000）
固件来源：`v1.1.0`，git `73c2692`，构建时间 `2026-12-08 21:21:47 CST`
镜像 SHA256：`fb7ac9f4b5bddd59f84befdb95ec5570b65202d700957d12565ebf683d1dac2d`

> 默认 LAN 为 `192.168.100.1/24`。刷机后执行 `s20p-version` 应显示同样的版本与 git commit。发布说明见 `docs/RELEASE_v1.1.0.md`。

> 本手册按“先备份、再刷机、可回滚”的顺序执行。任何一步没有把握，先停下来备份。

---

## 0.1 刷机过程注意（v1.1.0）

- `sysupgrade -k` 的 stage2 写入需要时间，**至少等待 120 秒**再判断是否卡死；过早断电/重启会造成假失败或半写。
- 从 v1.0.x / 旧 SNAPSHOT 升级到 v1.1.0 时，旧版保留清单不含 `/etc/notify.conf`，通知 Webhook 会丢失；刷完后需在 LuCI `系统 → 通知渠道` 重填。
- v1.1.0 起 `/etc/notify.conf` 已加入 `/etc/sysupgrade.conf`，后续升级会保留。
- 模拟器里 sysupgrade 后 QEMU 的 hostfwd 可能短暂卡住，重启模拟器进程即可；真机不涉及此问题。

## 0. 刷机前必须确认

- [ ] 已能通过 SSH 登录真机：`ssh root@192.168.100.1`（或当前管理地址）。
- [ ] 已知真机 eMMC 分区布局：`cat /proc/partitions`、`ls -l /dev/mmcblk0*`。
- [ ] 已准备 U 盘（ext4 最佳）或额外分区用于备份，剩余空间 ≥ 2 GB。
- [ ] 已下载固件并校验：
  ```sh
  sha256sum -c SHA256SUMS
  # 期望：immortalwrt-...sysupgrade.bin: OK
  ```
- [ ] 已准备原厂固件/回滚介质（原厂 sysupgrade 或编程器镜像）。
- [ ] 低峰期操作，刷机过程不要断电。

---

## 1. 刷机前备份（逐条执行）

### 1.1 备份 GPT 分区表

```sh
mkdir -p /mnt/sd/s20p-backup
sgdisk -b /mnt/sd/s20p-backup/gpt-backup.bin /dev/mmcblk0
sgdisk -p /dev/mmcblk0 > /mnt/sd/s20p-backup/gpt-layout.txt
```

### 1.2 备份 factory / 校准 / MAC

先确认分区：

```sh
cat /proc/partitions
ls -l /dev/mmcblk0p*
```

找到 factory（Wi‑Fi EEPROM/校准）分区后整块备份（下面的 `pX` 换成实际编号）：

```sh
dd if=/dev/mmcblk0pX of=/mnt/sd/s20p-backup/factory.bin bs=1M
sha256sum /mnt/sd/s20p-backup/factory.bin
```

同时记录：

```sh
ubus call system board > /mnt/sd/s20p-backup/board.json
ip link > /mnt/sd/s20p-backup/links.txt
```

### 1.3 备份配置与 Docker 数据

```sh
tar -czf /mnt/sd/s20p-backup/etc-config.tar.gz -C / etc/config etc/ddns etc/openclash 2>/dev/null
tar -czf /mnt/sd/s20p-backup/docker-data.tar.gz -C /opt docker 2>/dev/null
# 或使用固件自带备份（推荐）
/usr/sbin/router-backup --run
ls -lh /mnt/sd/router-backup/
```

### 1.4 记录当前网络配置

```sh
uci export network > /mnt/sd/s20p-backup/network.uci
uci export firewall > /mnt/sd/s20p-backup/firewall.uci
```

### 1.5 卸载 U 盘（刷机前）

```sh
sync
umount /mnt/sd 2>/dev/null || true
```

> 注意：如果 Docker data-root 在 U 盘/额外分区，先停止 Docker：`/etc/init.d/dockerd stop`。

---

## 2. 刷机

### 方式 A：LuCI（推荐）

1. 浏览器打开 `http://192.168.1.1`，登录。
2. `系统 → 备份/刷机 → 刷写固件`。
3. 选择 `immortalwrt-mediatek-filogic-supergateway_s20p-squashfs-sysupgrade.bin`。
4. **首次从原厂/其他固件迁移：取消“保留配置”**（干净刷）。
5. 确认刷写，等待设备自动重启（约 2–5 分钟）。

### 方式 B：SSH

```sh
scp immortalwrt-mediatek-filogic-supergateway_s20p-squashfs-sysupgrade.bin root@192.168.1.1:/tmp/
ssh root@192.168.1.1
sysupgrade -v /tmp/immortalwrt-mediatek-filogic-supergateway_s20p-squashfs-sysupgrade.bin
```

从旧版 OpenWrt 升级且想保留配置：去掉 `-n`（默认保留）。
从原厂或其他固件迁移：加 `-n`（不保留配置）。

### 刷机后

- 设备默认地址 `192.168.1.1`，无 Wi‑Fi 密码预设（以 LuCI 无线页面为准）。
- 首次启动约 1–2 分钟，期间不要断电。

---

## 3. 回滚

### 3.1 回滚到原厂/旧固件

1. 下载对应原厂 sysupgrade 镜像。
2. LuCI `系统 → 备份/刷机` 刷入；或 SSH `sysupgrade -n <原厂镜像>`。
3. 若分区表被破坏：
   ```sh
   sgdisk --load-backup=/mnt/sd/s20p-backup/gpt-backup.bin /dev/mmcblk0
   ```
4. 若 bootloader 异常，使用 MTK 刷机工具/编程器 + 备份的 BL2/FIP/factory 恢复。

### 3.2 恢复配置

```sh
/usr/sbin/router-restore --check /mnt/sd/router-backup/config-XXXX.tar.gz
/usr/sbin/router-restore /mnt/sd/router-backup/config-XXXX.tar.gz
# 需要同时恢复软件包时（仅同板同架构）：
/usr/sbin/router-restore --packages /mnt/sd/router-backup/config-XXXX.tar.gz
```

或 LuCI `系统 → 定时备份 → 恢复`。

---

## 4. 首次启动检查清单

- [ ] **立即设置 root 密码**：LuCI 首页黄色提示 → 转到密码配置；或 `passwd`。
      （首启 root 为空密码，LAN 侧 SSH 可空密码登录；ttyd 已默认关闭。）
- [ ] 确认 WAN 获取地址：`ip -4 addr show`、`ip route`。
- [ ] 确认 DNS：`nslookup www.baidu.com 127.0.0.1`。
- [ ] 确认 NAT：客户端上网正常。
- [ ] 确认 offload 关闭：
      ```sh
      uci get firewall.@defaults[0].flow_offloading      # 0
      uci get firewall.@defaults[0].flow_offloading_hw   # 0
      nft list ruleset | grep -c "flow add"              # 0
      ```
- [ ] 如需 ttyd：先设密码，再 `uci set ttyd.@ttyd[0].enable=1; uci commit ttyd; /etc/init.d/ttyd restart`。
- [ ] 配置定时备份：`系统 → 定时备份`，目标选 U 盘/额外分区（不要选 overlay）。
- [ ] 如需 Docker：先确认 data-root 在 ext4 且有空间（见第 6 节）。

---

## 5. 双 WAN（已撤销，仅保留历史记录）

> 2026-12-05 起固件只保留单 WAN，mwan3/wanb 不再集成。以下内容仅用于历史参考，不要在新固件上执行。

> 双 WAN 是用户配置，固件不预置 wanb。

1. 创建 macvlan（示例，父接口按实际 WAN 口调整）：
   ```sh
   uci set network.macvlan1=device
   uci set network.macvlan1.type=macvlan
   uci set network.macvlan1.ifname=eth1
   uci set network.macvlan1.mode=bridge
   uci set network.macvlan1.name=macvlan1
   uci set network.macvlan1.macaddr='<与主 WAN 不同的 MAC>'
   ```
2. 创建 wanb（PPPoE，同账号）：
   ```sh
   uci set network.wanb=interface
   uci set network.wanb.device=macvlan1
   uci set network.wanb.proto=pppoe
   uci set network.wanb.username='<账号>'
   uci set network.wanb.password='<密码>'
   uci commit network
   /etc/init.d/network restart
   ```
3. 启用 mwan3：
   ```sh
   uci set mwan3.wanb.enabled=1
   uci commit mwan3
   /etc/init.d/mwan3 restart
   mwan3 status
   ```
4. 确认表路由：
   ```sh
   ip rule | grep -E 'lookup [0-9]+'
   ip route show table <wanb表号> | grep default
   ```
   若为空，触发 hotplug：
   ```sh
   ACTION=ifup INTERFACE=wanb DEVICE=macvlan1 /etc/hotplug.d/iface/99-wanb-mwan3-route
   ```
5. 策略建议：`balanced` + `sticky=1`；多客户端才容易看到比例分流。

---

## 6. Docker 配置（重要）

固件的 dockerd **不使用** `/etc/docker/daemon.json`，而是由 UCI 生成到 `/tmp/dockerd/daemon.json`。正确改法：

```sh
uci set dockerd.globals.data_root='/mnt/sda1/docker'   # 必须是 ext4/支持 symlink 的文件系统
uci set dockerd.globals.storage_driver=''              # 留空自动选择（overlay2/fuse-overlayfs）
uci set dockerd.proxies.http_proxy='http://<代理>:7890'
uci set dockerd.proxies.https_proxy='http://<代理>:7890'
uci commit dockerd
/etc/init.d/dockerd restart
docker info --format '{{.Driver}} {{.DockerRootDir}}'
```

注意：vfat/exFAT U 盘不支持 symlink，不能直接作为 data-root；overlay 根分区空间通常不足。

---

## 7. 已知问题 / 限制

| 项 | 说明 |
|---|---|
| 首启无密码 | root 空密码，LAN 侧 SSH 可登录；请立即设密码；ttyd 默认关闭 |
| offload 必须关闭 | 与 NAT1（fullconenat-sonic）和 mwan3 冲突；固件默认已关 |
| 双 WAN 需手动配置 | 固件不预置 macvlan/wanb |
| Wi-Fi 默认值 | 真机首次 Wi-Fi SSID/密码以 LuCI 为准，未在模拟器验证射频 |
| 备份含敏感信息 | DDNS/Wi-Fi 等凭据在备份中，U 盘请妥善保管 |
| 备份不含 Docker 数据 | Docker 目录需单独备份 |
| 上游未 pin | 后续构建可能随上游变动 |
| 真机未验证项 | Wi-Fi 射频/WED、PPE/HNAT、FullCone 任意源、IPv6、IPTV、双 PPPoE 长期比例 |

---

## 8. 故障排查

| 现象 | 排查 |
|---|---|
| 刷后无法上网 | `ip route`、`nslookup`、`nft list ruleset \| grep fullcone`；确认 offload=0 |
| mwan3 显示 unknown/offline | 检查 `ip rule` 与 wanb 表默认路由；触发 hotplug；确认 track_ip 可达 |
| LuCI 首页空白/500 | 检查 `/var/run/quickstart/http.sock` 是否存在；`/etc/init.d/quickstart restart` |
| OpenClash 启动失败 | 确认 `/etc/openclash/core/clash_meta` 指向 `/usr/bin/mihomo`；看 `/var/log/openclash.log` |
| Docker 拉取失败 | 确认 UCI 代理可用、DNS 正常；`docker info` 看 data-root/驱动 |
| 备份失败 | 确认目标挂载、空间、排除列表未删 `etc/config/network` |
| 忘记密码 | 通过 LuCI 救援模式/串口；或恢复备份 |
