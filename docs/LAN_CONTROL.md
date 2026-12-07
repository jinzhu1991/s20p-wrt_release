# 内网设备管控与流量监控（S20P 下一版设计）

- 日期：2026-12-07
- 目标：设备“停用网络”、限速/配额、流量监控职责清楚；只保留一套主路径，简单、有效、稳定。

## 0. 结论

| 能力 | 采用方案 | 是否需要额外引擎 |
| --- | --- | --- |
| 设备列表、备注、图标、静态 IP | QuickStart（`quickstart` + `luci-app-quickstart`） | 否 |
| 停用/恢复某个设备上网 | QuickStart 写 firewall UCI 规则，并同步生成 `quickstart-access.nft` 快路径 | 否 |
| 限速、分时策略、流量配额 | QuickStart 原生 provider：`quickstart-netpolicy` | 是，按需启用 |
| 历史流量/协议统计（LuCI 带宽监控） | `nlbwmon` + `luci-app-nlbwmon` | 否 |
| 实时设备流量卡片 | QuickStart 自己的 conntrack 采样（未启用原生 provider 时） | 否 |
| 定时任务 | `taskplan`，仅用于计划任务，不参与设备管控 | 否 |
| EQoS / Bandix | 不作为主方案；EQoS 当前禁用，Bandix 未安装 | 否 |

核心原则：

1. **停用网络不依赖 `quickstart-netpolicy`**。它走 firewall + nft，断网/重启后仍然生效。
2. **`quickstart-netpolicy` 只负责限速、配额和原生流量计数**。包要装进固件，但默认不启用；用户在 QuickStart 里启用限速时再启动。
3. **历史流量只认 nlbwmon**。数据库放 `/opt/share/nlbwmon`，重启不丢历史；QuickStart 首页的设备流量是实时视图，和 nlbwmon 的数字不要求完全一致。

## 1. 各包到底做什么

### `quickstart` + `luci-app-quickstart`

iStoreOS 的首页/设备管理后端和 LuCI 前端，当前 0.18.0。

负责：

- 设备发现、在线状态、名称/图标/分类
- 静态 IP / DHCP 绑定
- **“停用网络”**
- 首页卡片、设备流量实时视图
- 限速/配额的 UI 和策略编排

它自己是一个 Go 服务：

```text
/usr/sbin/quickstart serve --http-unix /var/run/quickstart/http.sock --unix /var/run/quickstart/local.sock
```

### `quickstart-netpolicy`

QuickStart 的**独立原生网络策略引擎**，基于 Bandix eBPF/TC 实现，当前 0.2.1-rc20261113。

它负责：

- 每设备限速（可带时间计划）
- 每设备流量配额（日/周/月/终身）
- 基于 eBPF 的每设备流量计数

它**不负责**“停用网络”。停用网络是 firewall/nft 规则。

当前固件没有它，所以 QuickStart 的限速页会显示“未安装”，`apk add` 也找不到包。

### `nlbwmon` + `luci-app-nlbwmon`

历史带宽监控，按内网设备/协议统计上传下载。LuCI 的“带宽监控”页面就是它。

- 数据源：内核 conntrack/netlink 计数
- 前端：`/usr/libexec/nlbwmon-action periods|download`
- **不走 ubus**，所以“二进制没有 ubus 字符串”不是页面坏的原因
- 当前数据库已迁移到 `/opt/share/nlbwmon`，`commit_interval=10m`

### `luci-app-eqos` / `eqos`

旧的限速兼容层。当前：

```text
eqos.config.enabled=0
eqos.config.download=100
eqos.config.upload=20
```

没有 device section，实际不参与当前的设备管控。QuickStart 仍把它列为兼容 provider，但不作为主方案。

### `bandix`

未安装。QuickStart 可以把它当可选 provider，但和 `quickstart-netpolicy` 不能同时在同一接口上执行策略。下一版不引入 Bandix。

### `taskplan`

计划任务框架，当前 `taskplan.@global[0].enabled=0`。它不参与“停用网络”，也不参与限速；每日 03:12 重启用的是 cron 里的 `safereboot.sh`。

## 2. “停用网络”的真实数据流

源码：`quickstart/backend/service/device_restriction_store.go`

### 2.1 停用

QuickStart 收到“停用网络”请求后：

1. 在 `/etc/config/firewall` 增加一条 rule：

   ```text
   config rule 'quickstart_block_e8517704d432'
       option name 'BL_E8517704D432'
       option src 'lan'
       option dest 'wan'
       option target 'REJECT'
       option proto 'all'
       option src_mac 'E8:51:77:04:D4:32'
       option quickstart_access_version '1'
       option quickstart_network 'lan'
       option device 'br-lan'
   ```

2. 同时调用 `syncImmediateAccessRules()`，把当前所有 `quickstart_block_*` 规则生成到：

   ```text
   /etc/config/quickstart-access.nft
   ```

   内容示例：

   ```text
   iifname "br-lan" ether saddr e8:51:77:04:d4:32 jump reject_to_wan comment "QuickStart pause E8:51:77:04:D4:32"
   ```

3. firewall 配置里已注册 include：

   ```text
   firewall.quickstart_access_prepend=include
   firewall.quickstart_access_prepend.type='nftables'
   firewall.quickstart_access_prepend.path='/etc/config/quickstart-access.nft'
   firewall.quickstart_access_prepend.position='chain-prepend'
   firewall.quickstart_access_prepend.chain='forward'
   ```

   这条 nft 规则在 `forward` 链最前面执行，先于 `ct state established,related accept`，所以已经建立的连接也会被断开。

### 2.2 恢复

QuickStart 删除对应的 firewall rule，然后重新生成 `quickstart-access.nft`；文件为空时就没有 pause 规则。

所以：

- `/etc/config/firewall` 里的 `quickstart_block_*` 是**持久化真源**
- `/etc/config/quickstart-access.nft` 是**快速生效镜像**
- 两套不是重复 bug，是设计上的 UCI 真源 + nft 快路径

### 2.3 重启/恢复

QuickStart 启动后会跑 `StartLANPolicyReconciliation()`，每 30 秒检查一次 access binding，确保重启或网络重绑后规则仍在正确的 LAN 上。

如果在“应用/校验”过程中重启，任务记录可能留下：

```text
recover / recovery_required
restore_task_snapshot
```

这表示任务被打断，需要恢复快照；不是规则层坏了。重新在 UI 点一次即可。2026-12-07 10:23～10:30 的 5 条记录就是重启前后留下的，10:37 的最新一条是 `verify/committed`。

## 3. 限速/配额：为什么是 `quickstart-netpolicy`

QuickStart 的 provider 选择文件：

```text
/etc/quickstart/rate-limit-provider
```

可选值：

```text
eqos              旧兼容层
bandix            可选 eBPF 引擎（未安装）
quickstart-native 原生 quickstart-netpolicy
```

默认是 `eqos`。原生 provider 的能力检测在：

- `/usr/bin/quickstart-netpolicy` 是否存在
- `/etc/init.d/quickstart-netpolicy` 是否存在
- UCI `quickstart-netpolicy.main` 是否 enabled
- 引擎的健康检查是否通过

QuickStart 的“启用”动作会：

```text
uci set quickstart-netpolicy.main.enabled=1
uci commit quickstart-netpolicy
/etc/init.d/quickstart-netpolicy enable
/etc/init.d/quickstart-netpolicy start
```

`quickstart-netpolicy` 的默认配置：

```text
config quickstart-netpolicy 'main'
    option enabled '0'
    option network 'lan'
    option interface 'br-lan'
    option port '8765'
    option data_dir '/usr/share/quickstart-netpolicy'
    option log_level 'info'
    option traffic_history '0'
    option dns_monitoring '0'
```

下一版只把包装进固件，**保持默认关闭**：

- 不用限速的用户：不会多挂 eBPF，不影响上网
- 用限速的用户：QuickStart 页面点“启用”，它自己写 UCI、启动服务
- 不引入 Bandix，避免两个 eBPF 引擎争同一接口

已验证：在真机用 dummy 接口启动 0.2.1 二进制，`/api/v1/system/health` 返回 `healthy`，traffic 模块正常；不需要内核额外 BTF（二进制自带）。

## 4. 流量监控：两套视图，职责不同

### 4.1 nlbwmon（历史/明细）

- 数据源：内核 conntrack/netlink
- 页面：LuCI“带宽监控”
- 数据目录：`/opt/share/nlbwmon`（eMMC，重启保留）
- 提交间隔：`10m`（减少 eMMC 写入；页面实时数据仍从守护进程内存取）
- 周期：`2026-12-01/30`
- 页面读取：`/usr/libexec/nlbwmon-action periods|download`

周期标签可能显示 `2026-11-30` 而不是 `2026-12-01`，这是 nlbwmon 的绝对周期按 UTC 对齐造成的；数据仍是当前周期，属于显示偏差，不影响统计。

### 4.2 QuickStart 设备流量（实时）

QuickStart 自己读 conntrack（`backend/service/lan_stats_linux.go`），用于：

- 首页设备流量卡片
- 设备详情里的实时上传/下载
- 配额采样

它和 nlbwmon 是两套独立采样：

- nlbwmon 偏历史、周期、协议
- QuickStart 偏当前设备、在线状态、配额

两边数字可能不同，属于采样窗口/口径差异，不是故障。

### 4.3 `quickstart-netpolicy` 流量

如果用户启用了原生 provider，QuickStart 会优先用 netpolicy 的 eBPF 计数；否则用 conntrack。nlbwmon 仍然独立工作。

## 5. 下一版构建落地

### 5.1 已加入

- `custom_feed.sh` 包列表加入 `quickstart-netpolicy`
- `deconfig/fragments/istore.config`、`deconfig/compile_base.config` 加入：

  ```text
  CONFIG_PACKAGE_quickstart-netpolicy=y
  ```

### 5.2 nlbwmon 默认值

`etc/uci-defaults/94-nlbwmon-defaults`：

```sh
mkdir -p /opt/share/nlbwmon
chmod 750 /opt/share/nlbwmon
uci set nlbwmon.@nlbwmon[0].commit_interval='10m'
uci set nlbwmon.@nlbwmon[0].refresh_interval='30s'
uci set nlbwmon.@nlbwmon[0].database_directory='/opt/share/nlbwmon'
uci set nlbwmon.@nlbwmon[0].database_interval='2026-12-01/30'
```

### 5.3 明确不做

- 不把 `quickstart-netpolicy` 默认 enable（按需启用）
- 不引入 Bandix
- 不用 EQoS 作为主限速方案
- 不用 taskplan 做设备停网
- 不在 LAN 上再加一套自建 nft 设备表

## 6. 刷机后验收清单

```sh
# 1. 包在不在
apk list --installed | grep -E 'quickstart|nlbwmon'

# 2. QuickStart 正常
/etc/init.d/quickstart status
ps | grep '[q]uickstart'

# 3. 停用网络：选一台测试设备，在 QuickStart 点“停用网络”
cat /etc/config/quickstart-access.nft
nft list chain inet fw4 forward | grep 'QuickStart pause'
uci show firewall | grep -A3 quickstart_block

# 4. 恢复网络：点“允许上网”，确认上面两处都清掉

# 5. nlbwmon
/usr/libexec/nlbwmon-action periods
/usr/libexec/nlbwmon-action download -t <period>
ls -lh /opt/share/nlbwmon/

# 6. 重启后再看 nlbwmon，历史应立即存在

# 7. 如果测试限速：QuickStart 里启用原生限速，然后
uci show quickstart-netpolicy
/etc/init.d/quickstart-netpolicy status
tc filter show dev br-lan ingress
```

## 7. Tailscale 为什么不在这套设备台账里

QuickStart 只面向 LAN（`br-lan`）设备，没有 `tailscale0` 采样器。Tailscale 节点和实时流量使用独立页面：

```text
VPN → Tailscale 流量
```

实现与限制见 `docs/TAILSCALE_TRAFFIC.md`。不要为了把 Tailscale 塞进 QuickStart 而改它的闭源后端。

## 8. 已知边界

1. **任务恢复**：应用策略时重启，任务会 `recovery_required`；重新点一次即可。不要手工改 `/etc/quickstart/task-transactions-v1.json`。
2. **周期标签**：nlbwmon 的 `2026-11-30`/`2026-12-01` 偏差是上游 `timing.c` 的 UTC 对齐问题；要彻底修需要给 nlbwmon 打本地午夜对齐补丁。
3. **eBPF 共存**：`quickstart-netpolicy` 不能和 Bandix 在同一接口同时执行策略；当前未安装 Bandix。与 `bridger` 的 fullcone eBPF 过滤器需要在刷机后实测。
4. **存储**：nlbwmon 数据库在 `/opt`；如果 eMMC 未挂载，会退回 overlay，历史可能不持久。
5. **两套流量数字**：nlbwmon 是历史统计，QuickStart 是实时设备视图；不要拿两边的瞬时值做逐字节对比。
