# DDNS 配置与脚本源说明（S20P）

更新时间：2026-12-07
适用：v1.0.2 及下一版（ddns-scripts 2.8.7）

## 1. 默认行为（不改）

- 默认 DDNS 服务的 IP 来源是 **网络 / 接口**：
  - IPv4：`ip_source='network'`、`ip_network='wan'`
  - IPv6：`ip_source='network'`、`ip_network='wan6'`
- 当前固件是**单 WAN**，因此默认配置不会取错接口。
- 默认服务是占位符（`yourhost.example.com` / `your_username`），刷机后需要自己填写。

## 2. 手动可选的“脚本源”

固件自带两个取址脚本：

| 脚本 | 用途 | 取址顺序 |
|---|---|---|
| `/etc/ddns/get_v4.sh` | IPv4 | `pppoe-wan` → `wan` → `eth1` |
| `/etc/ddns/get_v6.sh` | IPv6 | `pppoe-wan` → `wan` → `eth1`（过滤 `fe80::`） |

适用场景：
- 接口名不是标准的 `wan`（例如纯 PPPoE 环境只有 `pppoe-wan`）；
- 曾经配置过多 WAN，残留 `wanb`/第二拨号，担心 DDNS 取到错误地址；
- 希望 DDNS 明确绑定主 WAN。

### LuCI 设置方法

1. 打开 **服务 → 动态 DNS**
2. 编辑对应服务（IPv4 或 IPv6）
3. **IP 地址来源** 选择 **脚本**
4. 脚本路径填写（对应 UCI 的 `ip_script` 字段，不是 `script`）：
   - IPv4：`/etc/ddns/get_v4.sh`
   - IPv6：`/etc/ddns/get_v6.sh`
5. 保存并应用，然后重启 DDNS 服务

### CLI 设置方法

```sh
# IPv4 服务（把 myddns_ipv4 换成你的服务名）
uci set ddns.myddns_ipv4.ip_source='script'
uci set ddns.myddns_ipv4.ip_script='/etc/ddns/get_v4.sh'
uci commit ddns

# IPv6 服务
uci set ddns.myddns_ipv6.ip_source='script'
uci set ddns.myddns_ipv6.ip_script='/etc/ddns/get_v6.sh'
uci commit ddns

/etc/init.d/ddns restart
```

## 3. 为什么默认不强制用脚本

- 单 WAN 下 `network/wan` 已经是正确来源，强制脚本没有收益；
- 脚本源会让 DDNS 依赖 `/etc/ddns/*.sh` 的可执行权限和接口命名，增加排障面；
- 用户如果使用非标准接口或多 WAN，再手动切换即可。

## 4. 验证与排障

```sh
# 看当前服务的来源配置
uci show ddns | grep -E 'ip_source|ip_network|script'

# 手动执行脚本，确认能取到地址
/etc/ddns/get_v4.sh
/etc/ddns/get_v6.sh

# 重启并看日志
/etc/init.d/ddns restart
logread | grep -i ddns | tail -30
cat /var/log/ddns 2>/dev/null | tail -30

# 确认域名解析到当前 WAN 地址
nslookup yourhost.example.com
```

常见问题：
- **脚本无输出**：确认对应接口有全局地址；IPv6 需要 `wan6` 拿到非 `fe80` 地址。
- **权限**：`chmod 755 /etc/ddns/get_v4.sh /etc/ddns/get_v6.sh`。
- **仍报 updating failed**：先看 `/var/log/ddns` 里 provider 的返回；B-007 记录过“更新其实成功、warning 来自重拨后本地 DNS 仍旧”的情况。
- **日志报 `No or private or invalid IP '10.0.2.15'`**：这是 `upd_privateip=0`（默认）在拒绝私网地址，模拟器 WAN 就是 `10.0.2.15`；真机公网 IP 正常。模拟器验证脚本源时可临时 `uci set ddns.<svc>.upd_privateip=1`，测完恢复 0。
- **字段名**：脚本路径是 `ip_script`；写成 `script` 不会生效（2.8.7 代码只读 `ip_script`）。
- **IPv4/IPv6 混用**：`get_v4.sh` 只输出 IPv4，`get_v6.sh` 只输出 IPv6，不要交叉填。

## 5. 版本说明（下一版）

- v1.0.2：`ddns-scripts 2.8.6-r1`
- 下一版：升级到 **2.8.7**（本地覆盖包 `wrt_core/packages/ddns-scripts`，构建时替换 feed）
- 2.8.7 的主要变化：`init.d/ddns`、`dynamic_dns_functions.sh`、retry-count 迁移脚本、新增 `nomadns.net` provider；配置字段兼容，升级后建议重启一次 ddns 并检查日志。
- 升级不改变默认 `ip_source=network`，也不自动切换脚本源。

## 6. 相关提交与记录

- `9665c80`：引入 `ddns-scripts` + `luci-app-ddns`，并加入 `pppoe-wan` 优先的 `get_v4.sh` / `get_v6.sh`
- `docs/BACKLOG.md` B-007：DDNS 更新失败排查结论（provider 正常，warning 多来自重拨后 DNS 仍旧）
- 本次决定：升级 2.8.7；脚本保持“手动可选”；默认配置不变
