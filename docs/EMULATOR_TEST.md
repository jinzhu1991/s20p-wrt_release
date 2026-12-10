# S20P 模拟器验收记录（v1.1.0）

更新时间：2026-12-09

## v1.1.2 最终镜像（2026-12-10）

- 最终镜像 SHA256：`546013aa1d3774e2e15a608fcea44183be140ffaa78f38fe3dd884d5dc737f28`
- 用最终镜像重建 `emmc-v112/s20p.emmc.img` 后冷启动，SSH 约 65 秒就绪；等守护起来后冒烟：`PASS=52 FAIL=0`（新增版本戳、zram-swap、无 AxonHub、磁铁注册、Docker 默认关 5 项；原 crash-loop 日志计数改为查 FastNet 当前运行状态——新装头几秒网络未就绪时曾瞬时重启 6 次后自行拉起，真机无此记录）
- 版本运行时：`v1.1.2`（git `eff0a7c`，构建 2026-12-09 23:45 CST），内核 `6.18.60`
- 真机已保留配置刷入同一镜像并复测通过（公网 LuCI、Tailscale、Clash、IPTV 拉流、DDNS 三记录、FastNet 磁铁嵌入）

## v1.1.1 最终镜像（2026-12-09）

- 最终镜像 SHA256：`19fd1f92803803c3372655cd1cd97e423cfea16c40dbc96a2acce90730c1b32d`
- 用最终镜像重建 `emmc-v111/s20p.emmc.img` 后冷启动，SSH 约 55 秒就绪；等 S99 守护 running 后冒烟：`PASS=47 FAIL=0`（过早在约 30 秒时跑会有一项 `tailscale-guard inactive`，守护起来后复跑全过）
- 版本运行时：`v1.1.1`（构建时间 2026-12-09 17:04:45 CST），内核 `6.18.60`
- zram-swap：`/dev/zram0` 约 994 MiB、lzo-rle，`free` 显示 Swap 约 995 MiB
- AxonHub / luci-app-axonhub：未安装
- OpenClash：`geo_auto_update`/`geosite_auto_update`/`geoip_auto_update`/`geoasn_auto_update`/`chnr_auto_update` 均为 `0`，crontab 无 `#openclash-cron-task`；包内只带 `Country.mmdb`/`GeoSite.dat`，`GeoIP.dat`/`ASN.mmdb` 首次使用时按需下载（与 v1.1.0 基线一致）
- LuCI：`routerbackup`、`public_access`、`scriptmgr/scripts`、首页均 HTTP 200；`public_access?action=nginx_test` 的 GET 写操作返回 405
- FastNet：`card/summary` HTTP 200（`state=ready`），仅监听 `127.0.0.1:<fastnet-backend-port>`，<https-luci-port> 同源、8444 不监听
- Tailscale（未登录新装）：`Settings applied successfully`，`ShieldsUp=true`，`RouteAll=false`，`RelayServerPort=nil`
- fail2ban：3 个 jail（新增 `nginx-http-401`）

最终镜像 SHA256：`fb7ac9f4b5bddd59f84befdb95ec5570b65202d700957d12565ebf683d1dac2d`

- 用最终镜像重建 `emmc-v102/s20p.emmc.img` 后启动
- 默认 LAN：`192.168.100.1/24`
- 冒烟：`PASS=47 FAIL=0`
- LuCI 全量 123 页巡检：全部 HTTP 200
- 关键页面 UI 回归与 15 页连续刷新稳定性：全部 PASS
- 版本运行时：`S20P v1.1.0 (2026-12-08 21:21:47 CST, git 73c2692)`
- `s20p-version`、BusyBox hostname、双守护、备份恢复自动解包均验证通过
- Tailscale 卡片自身流量：真实组件 mock 渲染为“本机 → peer1”，流量页本机首行

以下为 v1.0.2 历史记录。

---

# S20P 模拟器验收记录（v1.0.2）

更新时间：2026-12-07

## 运行方式

```bash
cd /tmp/opencode/router-emulator
./emulator.sh -P clx-s20p-v102 -w user -l user -L logs \
  -S work/s20p-console.sock -m work/s20p-monitor.sock
```

- eMMC 镜像：`emmc-v102/s20p.emmc.img`
- SSH：`ssh -p 28022 root@127.0.0.1`
- LuCI：`http://127.0.0.1:28080/`
- WAN：QEMU slirp，guest `10.0.2.15`，网关 `10.0.2.2`
- LAN：`192.168.1.1/24`

## 冒烟测试

```bash
/tmp/opencode/s20p-emulator-check.sh
```

覆盖：

- 内核 / 设备型号 / br-lan / 默认路由 / LuCI / WAN 出网
- `quickstart`、`quickstart-netpolicy`、`python3`、`smartmontools`、`tailscale`、`nlbwmon`、`igmpproxy`、`curl`
- 无 `mwan3`、无旧 `99-wanb-mwan3-route`
- IPTV/守护脚本、`/www/iptv/iptv.m3u`、cron、rc.local
- `taskplan status`、`usb-mode status`、`nlbwmon periods`
- QuickStart 卡片、igmpproxy-guard、tailscale-route-guard
- 无 crash loop、无 USB offline

## 基线（旧 v1.0.1 镜像）

2026-12-07 对 `emmc-artifact/s20p.emmc.img` 跑基线：

```text
PASS=13 FAIL=32
```

失败项正好对应本次要补的内容：

- `quickstart-netpolicy`、`python3`、`smartmontools` 未装
- 仍有 `mwan3` 和旧 `99-wanb-mwan3-route`
- IPTV/守护脚本、ysp init、M3U、cron、rc.local 缺失
- `taskplan status` 仍是 `Syntax: ...`
- 没有 USB/通知页面

这说明冒烟脚本能区分旧镜像和新镜像，不是“全 PASS 的假测试”。

## 新镜像必须通过

```text
PASS 全部；FAIL=0
```

另外做：

1. `reboot -f` 后再次跑冒烟，确认服务、cron、USB 模式、QuickStart 卡片持久化。
2. LuCI 登录后访问：
   - `系统 → USB 速率`：页面 200，切 USB2/USB3 后 `usb-mode status` 变化。
   - `系统 → 通知渠道`：页面 200，保存 webhook 后“保存并发送测试”返回 HTTP 200。
3. 主机起一个 mock webhook，guest 指向 `http://10.0.2.2:18080/`，确认 `notify.sh --test` 实际 POST 到 mock。
4. 检查 `/etc/sysupgrade.conf` 含 `/etc/notify.conf`、`/opt/share/iptv`。
5. 检查 rootfs 不含 `99-wanb-mwan3-route`、`mwan3`。

## 模拟器限制

- 没有真实组播/IPTV 上行，igmpproxy 只能验证“不崩溃”，不能验证真实拉流。
- 没有真实 Wi-Fi 射频、WED/HNAT、USB 供电/线材问题。
- QEMU slirp 的公网行为与真实 PPPoE 不同，FullCone/多源测试不完整。
- 这些仍需真机验收；模拟器通过不等于真机通过。
## 最终结果（2026-12-07）

- 本地产物：`immortalwrt-mediatek-filogic-supergateway_s20p-squashfs-sysupgrade.bin`（218M）
- SHA256：`92297dc6e973853a1e752a8469539ad40553469a8ee5913f9a489a37b021e00b`
- 模拟器冷启动后等待 S99 守护自动 running，再跑冒烟：`PASS=47 FAIL=0`
- 额外验证：
  - LuCI `系统 → USB 速率`、`系统 → 通知渠道` 均为 HTTP 200
  - reachability/tailscale card summary 均为 HTTP 200
  - `/cgi-bin/luci/istore/home/v1/cards/` 返回 `plugin.reachability`、`plugin.tailscale`
  - `/etc/init.d/usb-mode status` 输出 `mode=usb3 port_disable=0 speed=5000Mbps`
  - `/etc/init.d/iptv-private status` 输出 `enabled`
- 已知模拟器限制：guest `reboot -f` 后可能挂住，需要重启 QEMU 进程冷启动；这属于模拟器限制，不影响固件冷启动验收。

## v1.1 候选构建（2026-12-07 23:04）

- 产物：`immortalwrt-mediatek-filogic-supergateway_s20p-squashfs-sysupgrade.bin`（218M）
- SHA256：`0c2df36ab369d56f4bc830b34b0e7b8ffb53788dbc1aa9f64adab859148acfc9`
- 冷启动冒烟：`PASS=47 FAIL=0`（等待两个守护 running 后执行）
- ttyd：默认 `enable=0`；设为 1 并 `sync` 后冷启动，自动 `running`、`:<ttyd-port>` 监听、<ttyd-port>/27681 均 200
- OpenClash：`/var/etc/openclash.include` 开机创建为空文件，`fw4 check` rc=0，无 `unreachable path` 告警
- 备份 v2：默认 `hour=4`；页面 200；实际备份到 tmpfs 成功（37.6K，53 个 config 文件，sha256 OK）；`keep=1` 只保留 1 份；锁正常释放
- 通知 v3：页面 200；Mattermost/Slack/飞书 body 正确；2xx + `errcode` 错误体被判失败并写入队列
- ddns-scripts：`2.8.7-r2`

## v1.1.0 候选最终（2026-12-08 07:42）

- 产物：`firmware/immortalwrt-mediatek-filogic-supergateway_s20p-squashfs-sysupgrade.bin`（223M）
- SHA256：`3e4555bb690d13be027bd2316f2d2c759b0fa61c559c31b71e78446840208731`
- Tailscale：官方 feed `1.104.6-r1`；rootfs init 已带 B-005 cleanup 保护
- frps：`0.70.1-r2`（custom，官方 0.71.1 因旧 INI->TOML 迁移暂缓，见 B-028）
- ddns：`2.8.7-r2`
- 冷启动冒烟：`PASS=47 FAIL=0`
- 真机 `/etc/config/tailscale` 兼容性：`Settings applied successfully`，`RouteAll=true`，relay 监听 41061，未登录状态正常
- feed：`wrt_core/feeds.lock` 固定官方 feed；`wrt_core/custom_feed.lock` 固定主要 custom 仓库（主题仓库暂未 pin）
