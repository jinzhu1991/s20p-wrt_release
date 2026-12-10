# CLX S20P（AX6000 Wi-Fi）固件构建仓库

本仓库用于构建 **CLX S20P / Super Gateway S20P**（MediaTek MT7986A，AX6000）的 ImmortalWrt 固件。仓库只保留 **`S20P-WIFI-YES`** 一个设备配置，避免多设备配置漂移。

## 当前方案

- 上游源码：`VIKINGYFY/immortalwrt`，分支 `owrt`
- 目标设备：`supergateway_s20p`
- 配置片段：`docker_deps,istore`
- NAT1：`fullconenat-sonic`（由上游内核/防火墙集成）
- 构建产物：`immortalwrt-mediatek-filogic-supergateway_s20p-squashfs-sysupgrade.bin`

历史来源：`dqsq2e2/wrt_release`；当前上游与设备型号已按 S20P 实机重建。

## 主要内置软件

基础/系统：

- Docker、iStore、LuCI、Samba4、UPnP、ttyd（网页终端，新装默认关闭）
- Argon / Aurora 主题、TurboACC（MTK）、标准 WOL、axonhub、quickstart

网络/代理：

- OpenClash + `mihomo-meta`（内核随固件附带，无需首次下载）
- tailscale、frp/frps、ddnsto、easytier、lucky
- ddns-scripts + luci-app-ddns，脚本固定优先读取 `pppoe-wan`
- 单 WAN（mwan3/双拨已移除；未来 USB 移动 PoE 再单独评估）
- smartdns、udpxy（组播转单播，IPTV 走 udpxy；不装 igmpproxy）
- aria2、hd-idle、nlbwmon、taskplan

已移除/不启用：

- `vlmcsd`：APK 版本号导致构建失败
- `msd_lite`：源码下载失败
- `honk`：不再使用
- `fullconenat-nft` 独立包：`owrt` 上游已集成 sonic fullcone

## 本仓库新增能力

1. **DDNS 取址修正**：`/etc/ddns/get_v4.sh`、`get_v6.sh` 固定优先 `pppoe-wan`。
2. **单 WAN 默认路由**：只保留 `pppoe-wan`，不再预置 wanb/mwan3。
3. **SmartDNS 默认上游**：仅在用户未配置上游时补两个公共 DNS。
4. **OpenClash 内核内置**：`mihomo-meta` + `/etc/openclash/core/clash_meta` 软链，首次启动不再下载内核。
5. **定时配置备份/恢复**：
   - LuCI：**系统 → 定时备份**
   - `/usr/sbin/router-backup`、`/usr/sbin/router-restore`
   - 支持 U 盘/额外分区、可配置路径/子目录/保留份数/排除列表
   - 备份只取 `sysupgrade -l` 列表并排除可重新下载的数据，单份约 74 KB
   - 带 SHA-256、设备型号/架构校验；跨设备恢复会被拒绝
   - “同时恢复缺失软件”需显式勾选，且只装同名包、跳过 kernel/base/kmod
6. **固件更新入口**：quickstart 的“固件更新”磁贴跳转到 LuCI 原生 sysupgrade 页面。
7. **LuCI 首页修复**：istore backend 改为 quickstart Unix socket，并保留 TCP 3038 回退。
8. **ttyd 兼容 lws 5.1**：补丁修复启动即退出；新装默认关闭，避免无密码时暴露网页 shell。

## 本地编译

```bash
sudo apt -y update
sudo apt -y full-upgrade
sudo apt install -y dos2unix libfuse-dev jq dwarves gawk libncurses-dev
sudo bash -c 'bash <(curl -sL https://build-scripts.immortalwrt.org/init_build_environment.sh)'

git clone https://github.com/jinzhu1991/s20p-wrt_release.git
cd s20p-wrt_release
./build.sh S20P-WIFI-YES config_preview
./build.sh S20P-WIFI-YES debug
./build.sh S20P-WIFI-YES
```

调试/预览：

```bash
./build.sh S20P-WIFI-YES config_preview
./build.sh S20P-WIFI-YES debug
./build.sh S20P-WIFI-YES container
```

## GitHub Actions 云编译

- **Build WRT**：手动触发，`Device Model` 选择 `S20P-WIFI-YES`，产出 Artifact。
- **Release WRT**：手动触发，从构建产物发布 Release（只发布人工验证过的版本）。
- **Upstream Watch**：每 6 小时检查上游，发现新上游 commit 自动构建+发布（定时/手动触发）。
- **push 不触发任何构建**：`upstream_watch` 的 `push` 触发器已移除，避免日期 tag 覆盖 SemVer Release；所有 Release 必须人工确认后手动创建。

编译完成后在 Actions 的 Artifacts 下载固件。Release 由 upstream watch / release workflow 管理。

## 编译与测试流程

见 [BUILD_CHECKLIST.md](BUILD_CHECKLIST.md)。当前验证记录见 [docs/VALIDATION.md](docs/VALIDATION.md)，刷机与回滚见 [docs/FLASH_GUIDE.md](docs/FLASH_GUIDE.md)。每次 push/PR 会运行 `.github/workflows/ci_tests.yml` 的回归测试和语法检查。

强制流程：

1. `config_preview`
2. `debug`
3. 云编译
4. 模拟器启动与功能测试
5. 真机验证（Wi-Fi 射频 / HNAT / Full Cone 最终行为）

## 重要说明

- **硬件 offload 与 NAT1 互斥**：当前默认关闭 `flow_offloading` / `flow_offloading_hw`。
- **单 WAN**：只保留 `pppoe-wan`；mwan3、wanb、双拨配置不再集成。
- **新装无 root 密码**：首次启动请先设置密码，再启用 ttyd / OpenClash 管理入口。
- **备份含敏感信息**：DDNS、Wi-Fi 等配置会进入备份，U 盘需妥善保管。Docker 数据目录可按需单独勾选备份。
- **Docker data-root**：需放在 ext4 且有足够空间；vfat 不支持 symlink，overlay 根目录只有约 320 MB。
- **真机刷机仍需谨慎**：刷前备份 GPT、factory、配置和 Docker 数据；确认回滚方案。

## 项目结构

- `wrt_core/compilecfg/S20P-WIFI-YES.ini`：源码与片段配置
- `wrt_core/deconfig/S20P-WIFI-YES.config`：设备与软件包配置
- `wrt_core/deconfig/fragments/`：可组合片段
- `wrt_core/modules/`：构建阶段脚本
- `wrt_core/patches/`：补丁
- `wrt_core/files/S20P-WIFI-YES/`：注入到固件的设备专用文件/脚本
- `.github/workflows/`：构建、发布、上游监控

## 许可证

GPL-3.0（继承自上游项目）。再发布时请保留版权、作者署名与来源信息。

## 下载

正式固件：**GitHub Releases → `v1.1.0`**；真机基线为 `v1.1.2`，`main` 上的运行时修复批次标记为 `v1.1.3`，待构建发布

- `immortalwrt-mediatek-filogic-supergateway_s20p-squashfs-sysupgrade.bin`
- `SHA256SUMS`（下载后执行 `sha256sum -c SHA256SUMS`）
- 刷机与回滚：见 [docs/FLASH_GUIDE.md](docs/FLASH_GUIDE.md)

版本规范：SemVer（`v1.0.0`）；构建 run/commit/时间记录在 Release 正文，不写入 tag。

## 后续计划

未进入固件的需求与构建待办见 [docs/BACKLOG.md](docs/BACKLOG.md)。
