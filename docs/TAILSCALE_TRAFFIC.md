# Tailscale 节点与实时流量（2026-12-07）

## 为什么 QuickStart 显示“流量采样暂不可用”

QuickStart 的“设备管理”只面向 LAN：

- 设备发现基于 `br-lan`、DHCP/ARP/NDP
- 流量采样基于 LAN conntrack
- 它没有 Tailscale 节点模型，也没有 `tailscale0` 采样器

所以当网络列表里出现 `network.tailscale` / `tailscale0` 时，QuickStart 能识别这个网络，但无法把 Tailscale 对端节点纳入 LAN 设备流量统计，于是显示：

```text
流量采样暂不可用，设备清单仍可正常使用
```

这**不是 Tailscale 服务坏了**，是 QuickStart 的能力边界。

## 现有 Tailscale 页面

`luci-app-tailscale-community` 已经提供：

- 本机 Tailscale IP、版本、Tailnet
- 节点列表：在线状态、主机名、Tailscale IP、OS、直连/中继
- 每个节点的累计 RX/TX
- 节点过滤、Exit Node、路由、防火墙设置

入口：

```text
VPN → Tailscale
```

注意：这里显示的是 **tailscaled 启动以来的累计值**，不是实时速率；tailscaled 重启后归零。

## 首页磁贴：Tailscale 流量

QuickStart 首页的“磁贴编辑”支持外部卡片（`quickstart-card-v1`）。已增加一个磁贴：

```text
/home → 磁贴编辑 → 磁贴库 → Tailscale 流量
```

实现：

```text
usr/share/quickstart/cards.d/tailscale.json
www/luci-static/tailscale/quickstart/card.62b62f06.js
usr/lib/lua/luci/controller/tailscale_card.lua
```

磁贴数据接口：

```text
/cgi-bin/luci/admin/services/tailscale/card/summary
```

磁贴每 3 秒拉取一次，只显示在线节点和实时速率，默认最多 8 行；摘要形态最多 2 行。磁贴底部“查看全部”打开完整页面。QuickStart 的卡片注册接口已返回 `plugin.tailscale`，说明清单被正确识别。

## 详细页面：Tailscale 节点流量

完整表格放在只读页面：

```text
VPN → Tailscale 流量
```

实现：

```text
www/luci-static/resources/view/tailscale-traffic.js
usr/share/luci/menu.d/luci-app-tailscale-traffic.json
```

数据源：

```text
ubus tailscale get_status
```

该 RPC 由 `luci-app-tailscale-community` 提供，返回每个 peer 的 `tx` / `rx` 累计字节。

页面每 3 秒刷新一次，用相邻两次累计值做差计算：

```text
rx_rate = (rx_now - rx_prev) / elapsed
tx_rate = (tx_now - tx_prev) / elapsed
```

显示：

- 本机 Tailscale IP / Tailnet
- 在线节点数 / 总节点数
- 节点名、Tailscale IP
- 直连地址或 DERP 中继
- 下载实时速率 + 累计
- 上传实时速率 + 累计
- 最后在线

不新增守护进程，不挂 eBPF，不改 QuickStart 闭源后端。

## 为什么不把 Tailscale 放进 nlbwmon

实测给 nlbwmon 增加 `100.64.0.0/10` 后，用路由器本机 ping Tailscale 对端，`nlbwmon-action download` 仍然没有 Tailscale 记录。

原因是：

- nlbwmon 统计的是转发 conntrack 流
- 路由器本机到 Tailscale 对端是本地输出，不经过 forward
- `tailscale0` 是 TUN，QuickStart/nlbwmon 都不会自动把它当成 LAN 设备

因此 Tailscale 节点流量应该走 **Tailscale 自身的 peer counters**，不要继续往 nlbwmon 里塞 CGNAT 网段。

## 已知限制

1. 速率是 3 秒窗口的瞬时值，第一次打开页面第一行可能是 0。
2. `tx`/`rx` 是 tailscaled 启动以来的累计值；tailscaled 重启后会从 0 开始，页面会把负差值归零。
3. 页面只读，不提供断开节点、切换 Exit Node 等写操作；这些仍在原 Tailscale 页面。
4. 依赖 `luci-app-tailscale-community` 的 ACL；如果 Tailscale 应用未安装，菜单不会显示。
