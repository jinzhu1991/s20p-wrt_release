# Padavan opt-script 全量脚本笔记（2026-12-09）

来源：`https://opt.cn2qq.com/`，完整解包 `opt-script.tgz`（335 KiB）。

方法：静态阅读 + 关键字/函数/依赖统计，**没有执行任何第三方脚本**。

## 统计

- 模块脚本：**71** 个
- Web UI 包装脚本：**64** 个
- 根/辅助/清单文件：**16** 个
- 死脚本/占位：**9** 个（Sh03_jbls.sh, Sh19_chinadns.sh, Sh27_speedup.sh, Sh43_cloudxns.sh, Sh45_server_chan.sh, Sh47_ssrserver.sh, Sh51_xun_lei.sh, Sh53_you_ku.sh, Sh59_trans_late.sh）
- 适用性统计：✅ 0 / ◐ 14 / ❌ 48 / 🗑 9

图例：

- ✅ 值得直接借鉴/适配
- ◐ 可借鉴思路，或按需开启
- ❌ 不适用，或已有更合适替代
- 🗑 死脚本/占位

## 模块脚本全表

| 脚本 | 分类 | 作用/思路 | 适用 | 备注 |
|---|---|---|---|---|
| `Sh01_mountopt.sh` | 存储/环境 | Padavan /opt 挂载、optware 安装与升级；USB/CIFS 选择 | ❌ | OpenWrt 用 overlay + /opt，机制不同 |
| `Sh02_kms.sh` | 系统服务 | vlmcsd KMS，给 Windows/Office 提供激活 | ❌ | 已评估，不采纳；当前无需求，keepalive 思路已由 scriptmgr 覆盖 |
| `Sh03_jbls.sh` | 死脚本 | 开头直接 exit，注释写“失效清理” | 🗑 | 仅占位 |
| `Sh04_mento_hust.sh` | 网络认证 | HUST 校园网 MentoHUST 认证 | ❌ | 校园网专用 |
| `Sh05_cry_fs.sh` | 存储/加密 | CryFS 加密文件系统 | ❌ | 路由器不需要 |
| `Sh05_go_cryptfs.sh` | 存储/加密 | gocryptfs 加密文件系统 | ❌ | 路由器不需要 |
| `Sh08_hysteria.sh` | 代理 | Hysteria 代理客户端 | ❌ | 已有 OpenClash/其他方案 |
| `Sh09_chinadns_ng.sh` | DNS | ChinaDNS-NG 国内外 DNS 分流 | ❌ | 已有 SmartDNS/OpenClash DNS |
| `Sh10_clash.sh` | 代理 | Clash 完整管理器：订阅、配置校验、TPROXY、DNS、面板、keepalive | ◐ | OpenClash 已覆盖；借鉴配置校验/备份/通知 |
| `Sh11_ad_byby.sh` | 广告过滤 | Adbyby 广告过滤引擎 | ❌ | 已有 AdGuardHome/OpenClash，不建议叠加 |
| `Sh12_ad_m.sh` | 广告过滤 | ADM 广告过滤引擎 | ❌ | 已有替代 |
| `Sh13_kool_proxy.sh` | 广告过滤 | KoolProxy 广告过滤/HTTPS 证书 | ❌ | 已有替代，维护成本高 |
| `Sh14_kcp_tun.sh` | 代理 | KCPTun UDP 加速 | ❌ | 已有 OpenClash |
| `Sh15_ss.sh` | 代理 | Shadowsocks 客户端与分流 | ❌ | 已有 OpenClash |
| `Sh16_cow.sh` | 代理 | COW 代理 | ❌ | 已有 OpenClash |
| `Sh17_meow.sh` | 代理 | MEOW 代理 | ❌ | 已有 OpenClash |
| `Sh18_v2ray.sh` | 代理 | V2Ray 客户端/服务端管理 | ❌ | 已有 OpenClash |
| `Sh19_chinadns.sh` | 死脚本 | 失效清理占位 | 🗑 | 仅占位 |
| `Sh20_fakeincn.sh` | DNS | Fake-IP/中国域名分流 | ❌ | OpenClash fake-ip 已覆盖 |
| `Sh21_mproxy.sh` | 代理 | mproxy 小型代理 | ❌ | 已有替代 |
| `Sh22_tinyproxy.sh` | 代理 | tinyproxy HTTP 代理 | ❌ | 已有替代 |
| `Sh23_vpnproxy.sh` | 代理 | VPN 代理组合 | ❌ | 已有替代 |
| `Sh24_ssserver.sh` | 代理服务端 | Shadowsocks 服务端 | ❌ | 无需求 |
| `Sh25_softether.sh` | 远程接入 | SoftEther VPN 服务端 | ❌ | 已评估，不采纳；Tailscale 已覆盖 |
| `Sh26_upd2pro.sh` | 系统维护 | optware/扩展脚本升级辅助 | ❌ | Padavan opt 专用 |
| `Sh27_printer.sh` | USB/打印 | USB 打印机共享与固件加载 | ❌ | 已评估，不采纳；当前无 USB 打印需求 |
| `Sh27_speedup.sh` | 死脚本 | 失效清理占位 | 🗑 | 仅占位 |
| `Sh28_guest_kit.sh` | 网络认证 | GuestKit 访客网络/认证 | ❌ | 场景不匹配 |
| `Sh30_np_s.sh` | 远程接入 | NPS 内网穿透客户端/服务端 | ❌ | 已评估，不采纳；frps/Tailscale/DDNSTO 已覆盖 |
| `Sh31_orayd.sh` | 远程接入 | Oray 花生壳内网版 | ❌ | 已有 DDNSTO/Tailscale |
| `Sh32_frp.sh` | 远程接入 | frp 客户端/服务端管理 | ◐ | 已有 frps 0.70.1；借鉴 client/status |
| `Sh33_ngrok.sh` | 远程接入 | ngrok 隧道 | ❌ | 已有替代 |
| `Sh34_wifi_dog.sh` | 网络认证 | WiFiDog 强制门户认证（不是 WiFi watchdog） | ❌ | 易被名字误解；场景不匹配 |
| `Sh39_ipt2socks.sh` | 代理 | ipt2socks 透明代理转换 | ❌ | OpenClash 已覆盖 |
| `Sh40_dns_com_pod.sh` | DDNS | DNS.com DDNS，IPv4/IPv6/多域名 | ◐ | ddns-scripts 默认服务里不一定有；可按需加 provider |
| `Sh41_dnspod.sh` | DDNS | DNSPod DDNS，查记录后变化才更新 | ◐ | ddns-scripts 有 DNSPod；借鉴 change-only/日志 |
| `Sh42_aliddns.sh` | DDNS | 阿里云 DNS DDNS，多域名/TTL/签名 | ◐ | ddns-scripts 可选 provider；借鉴多记录/TTL |
| `Sh43_cloudxns.sh` | 死脚本 | 失效清理占位 | 🗑 | 仅占位 |
| `Sh43_huaweidns.sh` | DDNS | 华为云 DNS DDNS，token/Zone/记录管理 | ◐ | ddns-scripts 默认不一定有；可按需加 provider |
| `Sh44_cloudflare.sh` | DDNS | Cloudflare DDNS，Token/Email+Key、多域名、重复记录清理 | ◐ | ddns-scripts 有 Cloudflare；借鉴重复记录清理 |
| `Sh45_server_chan.sh` | 死脚本 | 失效清理占位 | 🗑 | 仅占位 |
| `Sh45_wx_send.sh` | 通知 | 微信推送（ServerChan/WxPusher 等） | ◐ | notify.sh 可加模板，不必搬脚本 |
| `Sh46_display.sh` | 显示/硬件 | OLED/相框天气与空气质量显示 | ❌ | S20P 无此硬件 |
| `Sh47_ssrserver.sh` | 死脚本 | 失效清理占位 | 🗑 | 仅占位 |
| `Sh48_Fast_Dick.sh` | 系统服务 | 迅雷快鸟提速（Xunlei FastDick） | ❌ | 服务已过时，依赖 Python/账号 |
| `Sh49_qcloud.sh` | DDNS | 腾讯云 DNSPod API DDNS | ◐ | ddns-scripts 可选 provider；借鉴签名/记录管理 |
| `Sh50_tg_bot.sh` | 通知 | Telegram Bot 推送/交互 | ◐ | notify.sh 可加 Telegram 模板 |
| `Sh51_xun_lei.sh` | 死脚本 | 失效清理占位 | 🗑 | 仅占位 |
| `Sh52_sync_thing.sh` | 存储/NAS | Syncthing 文件同步 | ❌ | 重，NAS 场景；已有 Docker/iStore |
| `Sh53_you_ku.sh` | 死脚本 | 失效清理占位 | 🗑 | 仅占位 |
| `Sh54_file_manager.sh` | 存储/NAS | FileBrowser/文件管理器 | ❌ | 已有 LinkEase/iStore 文件管理 |
| `Sh55_very_sync.sh` | 存储/NAS | Verysync/Resilio 同步 | ❌ | 重，NAS 场景 |
| `Sh56_gofly_way.sh` | 代理 | Goflyway 代理 | ❌ | 已有 OpenClash |
| `Sh57_virtual_here.sh` | USB/远程 | VirtualHere USB over IP | ❌ | 已评估，不采纳；当前无 USB over IP 需求 |
| `Sh58_tran_socks.sh` | 代理 | Transocks 透明代理 | ❌ | 已有 OpenClash |
| `Sh59_trans_late.sh` | 死脚本 | 失效清理占位 | 🗑 | 仅占位 |
| `Sh61_lnmp.sh` | Web/NAS | LNMP（Nginx/MySQL/PHP）与多 Web 应用 | ❌ | 太重，不适合路由器 |
| `Sh62_shellina_box.sh` | Web 终端 | Shellinabox 网页终端 | ❌ | 已有 ttyd |
| `Sh63_t_mall.sh` | Web/演示 | 天猫精灵/演示 UI + 微信推送 + caddy_tmall | ❌ | 用途混杂、legacy |
| `Sh84_v2raya.sh` | 代理 | V2RayA Web 管理面板 | ❌ | 已有 OpenClash |
| `Sh85_mad_dy.sh` | Web/NAS | Maddy 邮件服务器 | ❌ | 路由器不适合做邮件服务器 |
| `Sh86_go_tify.sh` | 通知 | Gotify 推送服务端/客户端 | ◐ | notify.sh 可加 Gotify 模板；服务端可选 |
| `Sh87_cad_dy.sh` | Web/NAS | Caddy Web/反代服务器 | ❌ | 已评估，不采纳；当前无 Web 服务需求 |
| `Sh88_ddns_go.sh` | DDNS | ddns-go 多提供商 DDNS | ❌ | 已评估，不采纳；ddns-scripts 已覆盖 |
| `Sh89_tailscale.sh` | 远程接入 | Tailscale 客户端管理、iptables、keepalive | ◐ | 已有官方 Tailscale 1.104.6；借鉴 keepalive/状态 |
| `Sh90_ddns_to.sh` | 远程接入 | DDNSTO 客户端，token/路由 ID/重启 | ◐ | 已有 DDNSTO；借鉴 token/状态/重试 |
| `Sh91_AdGuard_Home.sh` | DNS/广告 | AdGuardHome 安装/配置/启动 | ◐ | 已有包但默认未启用；按需 |
| `Sh92_arozos.sh` | Web/NAS | ArozOS Web 桌面 | ❌ | 太重 |
| `Sh93_zoraxy.sh` | Web/NAS | Zoraxy 反向代理 | ❌ | 已评估，不采纳；当前无反向代理需求 |
| `Sh94_netbird.sh` | 远程接入 | NetBird VPN | ❌ | 已评估，不采纳；Tailscale 已覆盖 |
| `Sh99_ss_tproxy.sh` | 代理 | Shadowsocks/透明代理框架（TPROXY/REDIRECT） | ❌ | OpenClash 已覆盖 |

## 分类统计

| 分类 | 数量 |
|---|---|
| 代理 | 15 |
| 死脚本 | 9 |
| 远程接入 | 8 |
| DDNS | 7 |
| Web/NAS | 5 |
| 存储/NAS | 3 |
| 广告过滤 | 3 |
| 网络认证 | 3 |
| 通知 | 3 |
| DNS | 2 |
| 存储/加密 | 2 |
| 系统服务 | 2 |
| DNS/广告 | 1 |
| USB/打印 | 1 |
| USB/远程 | 1 |
| Web 终端 | 1 |
| Web/演示 | 1 |
| 代理服务端 | 1 |
| 存储/环境 | 1 |
| 显示/硬件 | 1 |
| 系统维护 | 1 |

## Web UI 包装脚本（64 个）

这些 `www_sh/*` 都是薄 CGI：设置 `nvram` 开关、下载/更新对应 `ShNN_*.sh` 和 ASP 页面、`mount --bind` 到 `/www`、调用模块动作。

```text
ADM
AdGuardHome
Adbyby
Aliddns
ArozOS
COW
CloudXNS
DNSPod
Kcptun
MEOW
NetBird
Ngrok
SSR_Server
SS_Server
SS节点
SS配置
SoftEtherVPN
Wifidog
Zoraxy
caddy
chinadns
chinadns_ng
clash
cloudflare
cryfs
ddnsgo
ddnsto
filemanager
frp
gocryptfs
goflyway
gotify推送
guestkit
huaweidns
hysteria
ipt2socks
koolproxy
maddy
menu_title.sh
menu_title.txt
nps
qcloud
ss_tproxy
tailscale
tgbot
tmall
translate
transocks
upd2pro
v2ray
v2raya
verysync
virtualhere
假装在中国
家庭云提速
微信推送
搭建Web环境
相框设置
网页终端
自建微信推送
花生壳内网版
连接打印机
配置扩展环境
锐捷认证
```

可借鉴的是“UI 动作与业务脚本分离”的结构，不建议照搬 root CGI + ASP bind mount。

## 根/辅助/清单文件

| 文件 | 作用 | 适用 | 备注 |
|---|---|---|---|
| `script/init.sh` | 公共环境：PATH/LD_LIBRARY_PATH、网络检测、日志、i_app_restart/i_app_get_status 等 | ✅ | 最值得借鉴的公共层 |
| `script/sh_opt_script_check.sh` | 周期自检：crond、dnsmasq、服务状态、异常重启 | ✅ | 服务看门狗思路 |
| `script/sh_ezscript.sh` | 按钮/快捷脚本，状态联动 | ◐ | 触发器/快捷操作思路 |
| `script/sh_0_script.sh` | 启动/自定义脚本辅助 | ◐ | 需按 OpenWrt 重写 |
| `script/sh_upscript.sh` | 扩展脚本自身更新 | ◐ | 版本/校验思路，改用 SHA256/签名 |
| `up.sh` | 固件一键更新：锁、版本、MD5、型号匹配、mtd_write、日志 | ◐ | 借鉴锁/日志；不照搬 MD5/mtd_write |
| `mtd_storage.sh` | /etc/storage 打包到 MTD，save/load/backup/restore | ❌ | OpenWrt overlay 不需要 |
| `go.sh` | V2Ray 官方安装器 | ❌ | 无关 |
| `v2ray.sh` | V2Ray 辅助脚本 | ❌ | 无关 |
| `sh_onmp.sh` | ONMP/Web 环境安装器 | ❌ | 过重 |
| `sh_onmp8.sh` | ONMP/Web 环境安装器（8.x） | ❌ | 过重 |
| `nps.sh` | NPS 安装/辅助脚本 | ❌ | 可选功能，不搬 |
| `scriptsh.txt` | 脚本 MD5 清单 | ◐ | 清单思路；改 SHA256/签名 |
| `www_shsh.txt` | Web UI MD5 清单 | ◐ | 清单思路；改 SHA256/签名 |
| `app_ver_n.txt` | NVRAM 版本标记 | ◐ | 版本标记思路；OpenWrt 用 UCI/文件 |
| `md5.md5` | 整体 MD5 清单 | ❌ | MD5 不够，改 SHA256 |

## 与 S20P 现有能力对比

### 已有替代，不需要搬

- Clash / V2Ray / SS / Hysteria / TPROXY：已有 OpenClash
- Tailscale：官方 1.104.6
- frps：0.70.1；DDNSTO：已配置
- DNS：SmartDNS + OpenClash fake-ip；AdGuardHome 按需
- DDNS：ddns-scripts 2.8.7 + <ddns-provider-a>/<ddns-provider-b>
- 文件/NAS/下载：Docker、Samba、aria2、LinkEase/iStore
- 终端：ttyd；WOL：标准 WOL + etherwake
- 自定义脚本/触发器：scriptmgr

### 值得补的能力

1. **服务看门狗**（参考 `sh_opt_script_check.sh`）：定时检查 Tailscale/frps/ttyd/OpenClash/标准 WOL/scriptmgr，异常 logger + 可选重启。
2. **DDNS 变化才更新 + 失败通知**（参考 DDNS 系列）：当前 <ddns-provider-a> 的 `force_update=1` 每 12 分钟强制更新，应改为变化才更新；<ddns-provider-b> IPv6 加健康检查。
3. **Clash 运维增强**（参考 `Sh10_clash.sh`）：配置变更前备份、启动前 `clash -t` 校验、更新/重启失败通知；OpenClash 已有大部分。
4. **脚本模板库**（本地，不放线上）：备份、WAN 检测、WOL、服务自检、USB 通知、开机延迟任务。
5. **通知模板**：Telegram、Gotify、微信推送（参考 `Sh50_tg_bot.sh`、`Sh86_go_tify.sh`、`Sh45_wx_send.sh`），复用现有 `notify.sh`。
6. **已评估不采纳**：KMS、USB 打印机、VirtualHere、NPS、NetBird、SoftEther、Zoraxy/Caddy、ddns-go；当前有替代或无需求，脚本主要只是 binary + keepalive/port 逻辑，没有独特实现。

### 不建议搬

- Padavan `nvram` / `mtd_storage.sh` / `/etc/storage` / `cru.sh` / `i_app_*` / ASP bind mount
- `opt-file` 里旧的 MIPS/ARM 二进制，与 aarch64 不匹配；许可证/来源复杂
- MD5-only 更新、HTTP 下载、root CGI、明文 NVRAM 凭据
- 代理客户端/广告过滤引擎/重型 Web/NAS（LNMP、ArozOS、Syncthing、Verysync、Maddy 等）
- 校园网认证、迅雷快鸟、天猫精灵、OLED 相框等场景脚本

## 安全与质量问题

- 大量 `nvram`、`eval`、`killall`、`iptables`，直接复制会破坏 OpenWrt 的网络/防火墙。
- `up.sh` 只校验 MD5，没有签名；`wget --no-check-certificate` 兜底。
- `www_sh` 以 root 执行 CGI，攻击面大。
- 部分二进制/脚本来源不明，许可证不清。
- 有 9 个死脚本/占位（见上表），说明仓库本身也有历史包袱。
- 没有测试框架；很多脚本靠 `sleep`、字符串解析和重复代码。

## 优先级建议

**P0（2026-12-09 已真机落地）**

- DDNS：<ddns-provider-a> `force_update=0`；<ddns-provider-b> IPv6 健康检查 + 失败通知（`ddns-health.sh`）。
- 服务看门狗：Tailscale/frps/ttyd/OpenClash/WOL/scriptmgr/cron（`service-watchdog.sh`）。
- Clash：配置快照 + 重启失败通知（`openclash-guard.sh`，不替换 OpenClash）。

**P1（按需）**

- scriptmgr 本地模板库。
- 通知模板（Telegram/Gotify/微信），复用 `notify.sh`。

**P2（已评估，不采纳）**

- NPS、NetBird、SoftEther、Zoraxy/Caddy、ddns-go、KMS、USB 打印机、VirtualHere。
- 原因：当前 frps/Tailscale/DDNSTO/OpenClash/ddns-scripts 已覆盖；这些脚本主要是下载 binary、端口/配置、keepalive，通用逻辑已由 scriptmgr/service watchdog 覆盖。
- 唯一可留作参考：Caddy/Zoraxy 的“启动前配置校验”，当前无 Web 服务需求，不实现。

## 结论

Padavan 这套最值得学的是：**模块化生命周期、配置指纹、周期自检、日志、模块清单/版本、UI 与脚本分离**。

最不值得学的是：**把一堆 `nvram`/`mtd`/root CGI/旧二进制绑在一起**。

我们的路线保持：**脚本进固件仓库，GitHub 为源，构建时打包；本地模板/导入导出；不做运行时线上 root 脚本库。**
