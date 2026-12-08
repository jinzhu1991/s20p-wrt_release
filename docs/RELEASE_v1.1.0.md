# S20P v1.1.0 发布说明

## 1. 构建信息

| 项目 | 值 |
|---|---|
| 版本 | `v1.1.0` |
| 构建时间 | `2026-12-08 21:21:47 CST` |
| Git 提交 | `73c2692` |
| 镜像 | `firmware/immortalwrt-mediatek-filogic-supergateway_s20p-squashfs-sysupgrade.bin` |
| SHA256 | `fb7ac9f4b5bddd59f84befdb95ec5570b65202d700957d12565ebf683d1dac2d` |
| 上游基线 | ImmortalWRT `2800922`，内核 `6.18.60` |
| 目标板 | `supergateway_s20p`（mediatek/filogic） |
| 默认 LAN | `192.168.100.1/24` |

刷机后执行 `s20p-version` 即可看到同样的版本、构建时间和 git commit。

## 2. 关键包

| 包 | 版本 |
|---|---|
| tailscale | `1.104.6-r1`（官方 feed） |
| frps | `0.70.1-r2`（按决定暂不升级） |
| ddns-scripts | `2.8.7-r2` |
| luci-app-openclash | `0.48.002` |
| mihomo-meta | `1.19.34` |
| quickstart | `0.18.0-r1` |
| luci-app-store | `0.2.1-r1` |

manifest 中无 `mwan3` / `wanb`，符合单 WAN 决策。

## 3. 本版变更

- 备份 v3：归档内写入 `s20p-backup.manifest`，记录 `MODE` 和 `DATA_PATHS`
- 恢复自动化：`router-restore --full` 自动解包 `/opt`、Docker 卷、IPTV、自定义路径；LuCI 增加“同时恢复数据”
- 恢复安全：校验和、路径穿越、设备型号、系统路径保护、可移动介质挂载检查、空间预检、服务停止/失败回滚
- 通知 v3：Mattermost/Slack/Discord/飞书/钉钉/Gotify/ntfy/自定义模板；钉钉加签、飞书签名；默认模板与引导
- 版本标识：`S20P-v1.1.0`、构建时间、git commit、`/etc/s20p-release`、`s20p-version`
- OpenClash include：禁用时移除 firewall include，启用时补回，规避 `unreachable path`
- Tailscale 切官方 1.104.6，保留 cleanup guard；旧配置补齐 LuCI 所需字段
- Tailscale 自身流量：QuickStart 卡片与“Tailscale 流量”页新增本机节点流量（读取 `tailscale0` sysfs 计数），先本机、后其他节点
- feed pin：官方 feed 与主要 custom feed 全部锁定 commit
- LuCI 修复：通知空 URL、Tailscale 状态、Cloudflared 缺证书/日志、Lucky 权限误判、BusyBox hostname、启动后台任务脱离

## 4. 验证结果

- 静态产物校验：全部 PASS（版本、关键脚本、默认模板、旧清理脚本移除、关键包版本）
- 模拟器冒烟：**PASS=47，FAIL=0**
- LuCI 全量巡检：123 个页面 HTTP 200，无致命页面异常
- 关键页面交互/回滚：备份、恢复、通知、USB、ttyd、Tailscale、Aria2、Samba、Docker、frp、DHCP、防火墙等 PASS
- 关键页面连续刷新 3 次：15 个页面全部 PASS，服务稳定，无 fatal 日志
- 默认 LAN：全新 eMMC 首启 `br-lan = 192.168.100.1`
- Tailscale 卡片：真实组件 mock 渲染验证“本机 → peer1”顺序；`tailscale0` 计数接口正常
- 版本运行时断言：`DISTRIB_DESCRIPTION='S20P v1.1.0 (2026-12-08 21:21:47 CST, git 73c2692)'`
- `s20p-version`、BusyBox `hostname`、双守护均验证通过

- v3.1 R3 追加：通知 8 种 provider + 钉钉/飞书签名 + 55 连发队列封顶/淘汰/清空；Samba 匿名/认证/只读/UTF-8/4 并发；备份分级边界与 stale 锁/截断包；v1.1.0↔旧 SNAPSHOT 保留配置升级/降级；详见 `docs/TEST_EXECUTION_V3.md` §5–§6
- 同版本 `sysupgrade -k` 补测：`/etc/notify.conf` 前向保留 PASS；旧版→v1.1.0 的 notify 丢失为不可回溯迁移缺口（见已知限制）

详细记录：`docs/LUCI_UI_TEST.md`、`docs/TEST_EXECUTION_V3.md`、`docs/BACKUP.md`、`docs/NOTIFY.md`。

## 5. 已知限制

- frp 保持 0.70.1；0.71.1 的 INI→TOML 迁移见 `docs/BACKLOG.md` B-028
- Argon/Aurora 主题仓库未 pin（主体 custom feed 已 pin）
- SMB 调优未做，真机有线写入已验证正常
- 完整恢复是覆盖式：备份后新增的文件不会删除；Docker 镜像层不在备份内
- OpenClash 实际启用需要订阅配置；Tailscale 登录态需要真机凭据
- LuCI 页脚仍显示上游 LuCI 版本字样（`ImmortalWRT SNAPSHOT`），设备版本以 `s20p-version` 和系统信息中的 `DISTRIB_DESCRIPTION` 为准
- 通知加签依赖镜像内 `openssl-util`
- 从 v1.1.0 之前的旧版升级时，旧版保留清单不含 `/etc/notify.conf`，通知 Webhook 会丢失，刷机后需重填；v1.1.0 起已加入 `/etc/sysupgrade.conf`，后续升级保留
- `sysupgrade` stage2 写入需等待 ≥120 秒，勿提前断电/重启

## 6. 刷机前必做

1. 真机先刷新完整备份（配置 + Docker + `/opt/share/iptv`）
2. 记录当前 `uci export`、分区表、factory 分区
3. 使用 `sysupgrade -k` 保留配置刷入本镜像
4. 刷机后先执行 `s20p-version` 核对版本
5. 验证 Tailscale 登录态、frps、ttyd 自启、备份与通知
6. 如有异常，用刷机前备份回滚

刷机与回滚步骤见 `docs/FLASH_GUIDE.md`。
