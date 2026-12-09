# OAF / appfilter 安装记录（2026-12-08）

> **2026-12-09 更新：按用户要求，OAF/appfilter 已从真机卸载，并从下一次构建的
> deconfig 中移除。后续使用系统自带的“局域网设备管理/使用管理”完成设备级管控。
> 本文保留为安装与验证记录。**


设备：S20P v1.1.0，运行内核 `6.18.60`，固件镜像 `fb7ac9f4…`。

## 问题

iStore/应用管控尝试安装 `appfilter` 失败：

- `https://openwrt.eamonxg.fun/snapshots/apk/packages.adb: UNTRUSTED signature`
- `appfilter (no such package)`

根因有两个：

1. eamonxg 源是 Aurora/Shadcn 主题的第三方源，密钥已随主题放在
   `/usr/share/aurora/feed/eamonxg.pem`，但没有安装到 `/etc/apk/keys/`。
2. `appfilter` 属于 OAF（OpenAppFilter），需要 `kmod-oaf` + `appfilter` +
   LuCI 三层；当前 `distfeeds.list` 是 OpenWrt snapshot，不包含这些包。
   ImmortalWrt 官方快照的 `appfilter` 对应内核是 6.18.55，与本机 6.18.60
   不匹配，不能直接安装。

## 处理

- 将主题自带的 eamonxg 公钥复制到 `/etc/apk/keys/eamonxg.pem`，签名警告消失。
- 使用本机构建树里已有的 `custom_feed` OAF 源码，按运行内核 6.18.60 重新编译：

| 包 | 版本 |
|---|---|
| `kmod-oaf` | `6.18.60-r1` |
| `appfilter` | `7.0.3-r1` |
| `luci-app-oaf` | `7.0-r3` |
| `luci-i18n-oaf-zh-cn` | `0` |

构建目标：

```sh
make package/feeds/custom_feed/oaf/compile
make package/feeds/custom_feed/open-app-filter/compile
make package/feeds/custom_feed/luci-app-oaf/compile
```

安装：

```sh
apk add --allow-untrusted /tmp/oaf-pkgs/*.apk
/etc/init.d/rpcd restart
/etc/init.d/uhttpd restart
```

安装包已备份到 U 盘：

`/mnt/sd/oaf-packages/`

## 验证

- `lsmod`：`oaf` 已加载，`vermagic=6.18.60 SMP mod_unload aarch64`
- `oafd`、`rule_manager` 运行中
- `/etc/init.d/appfilter` 已 enable，`START=96`
- OAF 页面：**服务 → OAF行为管理**
- 仪表板：工作模式=网关模式，服务/引擎版本=7.0.3，特征库=26.01.01
- 网络：`ping 223.5.5.5` 正常，百度 HTTP 200
- Tailscale `100.99.99.1` 正常，OpenClash 仍运行
- 内存占用无明显异常

## 注意事项

- 当前只安装了 OAF，默认没有过滤规则；需要在 **应用过滤** 里添加规则。
- `fwx.advanced.disable_hnat` 默认 `0`。如果发现应用识别/统计不生效，
  在 OAF **设置 → 高级设置** 打开“禁用 HNAT”，或执行：

  ```sh
  uci set fwx.advanced.disable_hnat=1
  uci commit fwx
  /etc/init.d/appfilter restart
  ```

  这会关闭硬件 NAT 加速，可能降低转发性能。
- iStore “应用管控”卡片仍可能按旧包名 `appfilter` 走在线安装并报错；
  实际功能已安装，直接使用 **服务 → OAF行为管理** 即可。
- 当前 U 盘固件 `fb7ac9f4…` 不包含 OAF。已把 OAF 加入
  `wrt_core/deconfig/S20P-WIFI-YES.config`，下一次构建会直接集成。
- 回滚：`apk del luci-app-oaf luci-i18n-oaf-zh-cn appfilter kmod-oaf`，
  然后 `/etc/init.d/appfilter disable`。
