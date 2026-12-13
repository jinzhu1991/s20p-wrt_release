# 编译与测试流程（S20P-WIFI-YES）

> 仓库只保留 `S20P-WIFI-YES`。每次改动都按以下顺序执行；除非用户明确授权，不要跳过。

## 1. 编译前检查

```bash
./build.sh S20P-WIFI-YES config_preview
./build.sh S20P-WIFI-YES debug
```

必须检查：

- 设备识别为 `supergateway_s20p`
- 片段只有 `docker_deps,istore`
- 下游源码为 `VIKINGYFY/immortalwrt@owrt`
- `debug` 成功写出 `.config`
- 无与已选包相关的 `has a dependency/build dependency ... does not exist`
- 关键包存在：`ddns-scripts`、`luci-app-ddns`、`mihomo-meta`、`fullconenat-sonic`、`tailscale`、`frps`、`ddnsto`、`luci-app-store`

本机依赖（Ubuntu）：

```bash
sudo apt install -y gawk libncurses-dev dos2unix libfuse-dev jq dwarves
```

## 2. 构建

避免重复构建：

- 整理性提交可用 `[skip ci]`
- 手动触发一次 **Actions → Build WRT → S20P-WIFI-YES**
- 如要发布 Release，由 `Upstream Watch` / `release_wrt` 流程处理

构建后记录：

- run ID 与 conclusion
- Artifact 名称与大小
- manifest 中关键包版本

## 3. 产物验证

下载 Artifact 后检查：

```bash
grep -E '^(ddns-scripts|ddnsto|tailscale|frps|mihomo-meta|fullconenat-sonic|luci-app-store|quickstart|quickstart-netpolicy|python3|smartmontools)' \
  immortalwrt-mediatek-filogic.manifest
```

固件需验证：

- `sysupgrade` 镜像名包含 `supergateway_s20p`
- 内核与设备树为 MT7986A / S20P
- 镜像可被 `router-emulator` 用 S20P preset 启动

## 4. 模拟器测试（强制）

使用 `router-emulator` + S20P eMMC 分区备份。当前可用 preset：

```text
clx-s20p-artifact.ini
  soc=mt7986
  gmac0=mt7531
  ports=lan1:lan2:lan3:lan4:-:wan
  gmac1=rtl8221b
  gmac1-phy-addr=7
  port5=rtl8221b
  port5-phy-addr=5
  flash-type=emmc
  openwrt=supergateway_s20p
```

WAN 用 QEMU slirp，LAN 为内部 `192.168.1.0/24`。端口只绑定 `127.0.0.1`；若从 Tailnet 访问，用宿主侧代理监听 Tailscale 地址。

最低检查项：

- LuCI：http://127.0.0.1:28080 → 200
- SSH：127.0.0.1:28022
- LAN：br-lan `192.168.1.1/24`、DHCP、DNS
- WAN：slirp DHCP、默认路由、TCP 出网
- NAT：SNAT / DNAT / FullCone 规则存在
- 单 WAN：只有 pppoe-wan 默认路由，无 mwan3/wanb
- 首页：launcher / network / disk / docker 等 API 不再 500
- 服务：ttyd、SmartDNS、OpenClash、Docker、DDNS、DDNSTO、定时任务
- 备份：生成、校验、恢复、跨设备拒绝

详细结果见 [docs/VALIDATION.md](docs/VALIDATION.md)。

### 模拟器限制

- Wi-Fi 只有 WMAC/AP 接口，没有真实射频
- PPE/HNAT 硬件加速未模拟
- slirp 无真实组播、单外部源 IP，FullCone 任意源行为无法完整验证
- 普通 `reboot` 可能不复位，必要时用 `reboot -f`

## 5. 真机验证（最终）

刷机前：

1. 备份 GPT：`sgdisk -b <file> /dev/mmcblk0`
2. 备份 factory 分区、mac地址、无线校准
3. 备份 `/etc/config`、`/opt/docker`、`/mnt/sd` 中的用户数据
4. 准备原厂固件回滚方案
5. 设 root 密码后再启用 ttyd / OpenClash 管理入口

刷机后：

- 基础联网 + LuCI
- 单 WAN PPPoE；确认无 mwan3/wanb 残留
- FullCone 入向（最好用两个公网源验证）
- Wi-Fi 射频、WED/HNAT、硬件 offload 按需求确认
- Docker data-root 指向 ext4 且有空间
- 备份任务指向固定挂载点（如 `/mnt/sd`）

## 规则

- 未跑 `debug` 不允许云编译
- 未做模拟器验证不允许发布 Release
- 未做真机/回滚准备不建议刷真机
- 包名或依赖修正必须同步到 `custom_feed.sh` 或设备 `.config`
- 固件默认值变更必须同步更新 `wrt_core/files/S20P-WIFI-YES/`
