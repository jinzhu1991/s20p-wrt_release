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
