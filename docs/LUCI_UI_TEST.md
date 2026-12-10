# S20P LuCI 界面验收记录

更新时间：2026-12-08  
测试环境：模拟器 preset `clx-s20p-v102`，LuCI `127.0.0.1:28080`，Playwright + Chrome 真实浏览器交互  
测试基线：v1.1.0 候选镜像 `3e4555bb…` + 热修复文件；最终镜像 `fb7ac9f4…`（git `73c2692`）已重跑关键 UI 回归与 L0-03 升级模拟

> 说明：本轮全部配置操作均通过 LuCI 页面完成；SSH/UCI 只用于读取结果和核对服务状态。真机仅做只读页面核对，没有修改配置。

## 1. 全量页面巡检

- 自动登录后枚举菜单及子页面，共访问 **123 个页面**；
- 123 个页面 HTTP 状态均为 **200**；
- 每页保存截图到 `/tmp/opencode/luci-ui/screens/`；
- 巡检中发现并处理：
  - Cloudflared 隧道页缺证书时整页抛错；
  - Cloudflared 日志页日志文件不存在时未处理拒绝；
  - Tailscale 旧配置在页面显示未启用；
  - Lucky 因 `/usr` 为 root:root 775 被安全校验误拒；
  - 通知空 Webhook 误报成功；
  - 系统主机名修改缺少 BusyBox `hostname` applet。

## 2. 关键页面交互结果

| 页面 | 操作 | 结果 |
|---|---|---|
| 系统 → 系统 | 修改主机名并保存应用 | UCI 写入正确；运行中主机名未改变，定位为 BusyBox 未启用 `hostname` applet，已在配置中修复，待重编验证 |
| 系统 → 计划任务 | 添加/删除测试 cron | PASS，文件内容正确 |
| 系统 → 定时备份 | 修改配置、非法路径校验、启停调度、立即备份 | PASS；生成 `MODE=mixed DATA_PATHS=opt` 归档，页面显示“同时恢复数据” |
| 系统 → 定时备份 | UI 勾选“同时恢复数据”并点击恢复，自动重启 | PASS；`/opt` 与 Docker 卷文件恢复为备份内容，配置同步恢复 |
| 系统 → 通知渠道 | 钉钉/飞书签名、空 URL | 签名 PASS；空 URL 误报已修复并回归 PASS |
| 系统 → USB 速率 | USB2/USB3 切换 | UCI 切换 PASS；模拟器不保证物理速率变化，真机已有 5000↔480 验证记录 |
| 系统 → 终端 | 启用/停用 ttyd | PASS，服务与进程随页面切换 |
| VPN → Tailscale | 状态核对、服务开关 | 旧配置状态误显示已修复；开关服务 PASS |
| 服务 → frp | 页面端口与运行配置核对 | 模拟器 7000 一致；真机只读核对 <frp-port>/<frp-p2p-port>/<frps-dashboard-port> 一致 |
| 服务 → 网络共享 | 保存并应用 | PASS，Samba 保持运行 |
| 服务 → 带宽监控 | 保存并应用 | PASS，nlbwmon 保持运行 |
| 服务 → udpxy | 保存并应用 | PASS，配置可保存 |
| Docker → 配置 | 保存并应用 | PASS，Dockerd 保持运行 |
| NAS → Aria2 | 启用/停用 | PASS，服务与进程随页面切换 |
| 网络 → DHCP | 保存并应用 | PASS，dnsmasq 保持运行 |
| 网络 → 防火墙 | 保存并应用 | PASS，`fw4 check` rc=0，无 unreachable |
| 网络 → 无线 | 保存 | PASS |
| 服务 → OpenClash | 运行日志/插件设置等页签 | PASS，无页面异常 |
| 管控 → 任务设置 | 保存 | PASS |
| VPN → EasyTier | 保存 | PASS |
| VPN → Cloudflared | 配置/隧道/日志 | 缺证书/缺日志场景已修复，无页面异常 |
| 管控 → AxonHub | 页面加载 | 首次加载较慢，最终正常渲染 |
| 服务 → Lucky | 页面加载、维护页签 | 权限误判已修复，页面正常 |
| 服务 → DDNSTO | Shadow DOM 页面、刷新状态 | PASS，页面实际渲染正常 |

## 3. 稳定性

- 对 15 个关键页面各连续刷新 3 次；
- 页面内容均正常，无持续“加载视图中…”；
- 关键服务保持运行：uhttpd、rpcd、dockerd、tailscale、frps、samba4、nlbwmon、quickstart；
- UI 恢复重启后服务最终正常自启；模拟器完整启动约 2 分钟，主要耗时在 Docker 等服务启动；
- `rc.local` 的长任务已用 `setsid` 脱离 procd 进程组，避免 IPTV 守护最多 400 秒的等待拖住启动；
- `logread` 无 panic/crash-loop/fatal；
- `dmesg` 的 3 条匹配来自 `ramoops` 字样，不是内核故障。

## 4. 真机只读核对

通过 SSH 端口转发登录真机 LuCI，仅查看，不保存：

- frp 页面绑定端口：**<frp-port>**，与 `/var/etc/frps.ini` 一致；
- Tailscale：服务启用、Accept Routes 已勾选、Relay Port **41061**；
- 未修改真机任何配置。

## 5. 最终镜像复验

最终镜像 `fb7ac9f4b5bddd59f84befdb95ec5570b65202d700957d12565ebf683d1dac2d`（git `73c2692`）：

- `s20p-version` 显示 `VERSION=v1.1.0`、`BUILD_DATE=2026-12-08 21:21:47 CST`、`GIT_COMMIT=73c2692`
- `/etc/openwrt_release` 运行时版本描述保留完整构建时间与 git commit
- BusyBox `hostname` applet 可用
- 双守护启动正常，冒烟 `PASS=47 FAIL=0`
- 关键 UI 回归与 15 页稳定性复跑全部 PASS

仍待真机：刷新备份后刷入，验证 Tailscale 登录态与 frps/ttyd/备份通知。

## 6. Tailscale 卡片自身流量修复（2026-12-08）

- 现象：QuickStart 的 Tailscale 卡片只统计 peer 流量，缺少本机节点；详情页也没有本机行。
- 根因：`tailscale status --json` 的 `Self.RxBytes/TxBytes` 恒为 0，原卡片只读 peer 计数。
- 修复：
  - rpcd `get_status` 读取 `/sys/class/net/tailscale0/statistics/{rx,tx}_bytes`，新增 `self` 对象。
  - QuickStart 卡片先显示本机（hero 本机 ↓/↑ + 本机卡片），再显示其他节点。
  - `Tailscale 流量`页第一行固定为本机，随后才是 peer。
  - 卡片文件改名为 `card.a6e9a3fc.js`，避免浏览器缓存旧内容。
- 验证：模拟器用 mock `summary` 渲染真实卡片组件，文本顺序为 `OWRT / 本机` 在 `peer1` 之前；API `self` 返回 rx=86/tx=3391。
- 注意：本机计数来自 `tailscale0` 接口，tailscaled 重启后会归零。
