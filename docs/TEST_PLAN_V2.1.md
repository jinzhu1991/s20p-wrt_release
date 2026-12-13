# S20P-WIFI-YES 固件测试方案 v2.1（执行明细版）

更新时间：2026-12-08 09:05 CST
底稿：`/home/HOST_USER/TEST_PLAN.md` v1（2026-12-02，867 行 / 64 用例）
适用范围：v1.0.2 单 WAN 固件（本地构建 SHA256 `584fcba1bc94198a18255f511a75afa46722d0b0f9c0b6a3268e20b868dfa578`）

文档用途：逐条可执行测试清单。每条用例包含 **前置条件 / 步骤 / 精确预期 / 判定 / 证据 / 失败动作**；缺失字段由本轮 v2.1 统一补齐。
配套：`docs/TEST_EXECUTION_V2.md`（结果台账）、`docs/LAN_CONTROL.md`（内网管控设计）、`docs/BACKLOG.md`（B-005/B-006/B-008 等历史根因）、`/home/HOST_USER/TEST_REPORT.md`（v1 报告）。

### v2.1 升级说明（2026-12-08）

- 78 条主用例统一补齐显式“前置”和“失败动作”，不再依赖默认推断。
- 新增 E2b（ttyd 冷启动自启）：v1.0.2 实测 FAIL，v1.1 候选已 PASS；详见 E2b 与台账 §13。
- 执行台账已同步 v1.0.2 基线 + v1.1 候选追加验证，配套版本改为 v2.1。

---

## 0. 通用约定

### 0.1 环境速查（v1.0.2）

| 项 | 值 |
|---|---|
| 仓库 | `jinzhu1991/s20p-wrt_release`（本地 `/tmp/opencode/s20p-wrt_release`） |
| 上游 | `VIKINGYFY/immortalwrt@owrt`，pin `28009224876232b35ce495aca19c4cc61f50072c` |
| 目标 | `supergateway_s20p`（mediatek/filogic） |
| 构建方式 | 本地 `make -j10`（云 Actions 本轮不依赖） |
| 产物 | `owrt/bin/targets/mediatek/filogic/immortalwrt-mediatek-filogic-supergateway_s20p-squashfs-sysupgrade.bin` |
| 产物大小 | 218 MB（约 228,589,xxx B） |
| 产物 SHA256 | `584fcba1bc94198a18255f511a75afa46722d0b0f9c0b6a3268e20b868dfa578` |
| 内核 | `6.18.60` |
| 模拟器 preset | `clx-s20p-v102`（`gmac0=mt7531`、`gmac1=rtl8221b@phy7`、`port5=rtl8221b@phy5`、`flash-type=emmc`、`usb-port=3`） |
| eMMC 镜像 | `/tmp/opencode/router-emulator/emmc-v102/s20p.emmc.img`（1 GB） |
| LuCI | `http://127.0.0.1:28080`（root / 空密码） |
| HTTPS | `https://127.0.0.1:28443` |
| SSH | `ssh -p 28022 root@127.0.0.1`（空密码） |
| ttyd | `http://127.0.0.1:27681` → guest `:<ttyd-port>` |
| aria2 RPC | `http://127.0.0.1:26800` → guest `:<aria2-rpc-port>` |
| frps | `127.0.0.1:27000` → guest `:7000` |
| OpenClash API | `http://127.0.0.1:29090` → guest `:<clash-port>` |
| Samba | 模拟器默认**没有** 445 转发；E10 需在 preset 增加 `hostfwd=tcp:127.0.0.1:28445-192.168.1.1:445` 后冷启动 |
| guest LAN | `192.168.1.1/24`；WAN slirp `10.0.2.15`，网关 `10.0.2.2` |
| 冒烟脚本 | `/tmp/opencode/s20p-emulator-check.sh`（47 项） |
| 证据根目录 | `/tmp/opencode/emu_test_v2/`（本轮新建；截图/命令输出/日志差分） |

### 0.2 命令别名（写进测试机 `~/.bashrc`）

```sh
alias R='ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=5 -p 28022 root@127.0.0.1'
alias Rcp='scp -O -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -P 28022'
alias L='curl --noproxy "*" -s -o /dev/null -w "%{http_code}" -m 8 http://127.0.0.1:28080'
```

> 注意：宿主设置了 `http_proxy=127.0.0.1:7890`。访问 `TAILSCALE_HOST_IP`（Tailnet）时必须加 `--noproxy "*"`，否则会被代理拦截得到 000。

### 0.3 证据命名

```
/tmp/opencode/emu_test_v2/<阶段><ID>_<简述>.png    # 浏览器截图
/tmp/opencode/emu_test_v2/<阶段><ID>_<简述>.txt    # 命令输出
/tmp/opencode/logs/v2/<ID>_before.txt / <ID>_after.txt  # logread 差分
```

### 0.4 判定原则（v1 原样保留并强化）

- **PASS**：精确预期全部满足，且前后日志无新增致命错误。
- **FAIL**：任一精确预期不满足；立即记录证据，不静默修复。
- **PARTIAL**：功能链路部分可验证（如缺凭据/缺硬件），必须逐条写明“已验部分 / 未验部分 / 未验原因”，**汇总时禁止把 PARTIAL 升级成 PASS**。
- **SKIP**：仅模拟器物理无法覆盖（Wi-Fi 射频/PPE-HNAT/真实 IPv6 PD/组播流/USB3 物理速率/公网多源），标注“需真机”。
- **不把 HTTP 200 当充分条件**；必须同时验证配置、进程、端口、规则、日志四层。
- 任何“只看服务 status=running”的结论不算 PASS，必须有功能证据（数据面/文件/规则计数器）。

### 0.5 日志差分模板（每条用例前后执行）

```sh
R 'logread | tail -<http-port>' > /tmp/opencode/logs/v2/<ID>_before.txt
# ---- 执行用例 ----
R 'logread | tail -<http-port>' > /tmp/opencode/logs/v2/<ID>_after.txt
diff -u /tmp/opencode/logs/v2/<ID>_before.txt /tmp/opencode/logs/v2/<ID>_after.txt \
  > /tmp/opencode/emu_test_v2/<ID>_logdiff.txt
R 'dmesg | grep -iE "panic|oom|segfault"'                # 必须为空
R 'logread | grep -iE "panic|segfault|oom|killed process"'  # 必须为空
```

### 0.6 ttyd 归因标准（新增，依据 BACKLOG B-006）

ttyd 1.7.7 + libwebsockets 5.1 有已知问题，且真机曾出现“页面空白但 PTY 已输出”的渲染问题。判定必须区分四种情况，禁止混为一谈：

| 现象 | 归因 | 处理 |
|---|---|---|
| WS 收到 `0ImmortalWrt login:` 等 OUTPUT，且命令执行生效（文件/回显可核验） | 链路正常 | PASS；若页面空白另记 B-006 渲染问题 |
| WS 只收到 `1/bin/login (OWRT)`（SET_TITLE），无任何 `0` OUTPUT，子进程秒退，日志 `uv_write: ESRCH` | 终端链路失败 | 先排查客户端是否按 1.7.7 协议发送（token/init/输入前缀），协议正确仍失败才判 FAIL |
| 浏览器页面空白，但 WS/抓包已见 OUTPUT | B-006 渲染层 | 检查 `client_option=rendererType=dom`；不判固件 FAIL |
| 进程启动即退出、`strings ttyd` 无 `uv_run` | libwebsockets 5.1 回归（补丁丢失） | FAIL，检查 `wrt_core/patches/ttyd-lws51-uv-run.patch` 注入 |

判定必须附三样证据：客户端收帧日志、guest `logread | grep ttyd` 差分、`/proc/<pid>/cmdline`。

### 0.7 v1 → v2 变更总览

| 类别 | 内容 |
|---|---|
| 删除 | C7 mwan3 策略页、C8 wanb 路由表、D4 mwan3 重启、F1/F2 wanb 断开恢复、F3 多客户端分流、H1 mwan3 nft、H2 conntrack mark；E6 DDNS 的 `pppoe-wan` 优先序断言改为单 WAN 说明 |
| 保留 | A1–A4、B1–B8、C1–C6、C9–C12、D1–D6、E1–E12（除 mwan3 相关）、F4/F6/F7、G1–G6、H3–H9 |
| 升级为功能级 | v1 中 PARTIAL 的 Samba（E10）、UPnP（E11）、nlbwmon（H9）、ttyd（E2）全部改为必须真数据面验证 |
| 新增 | B9 USB 默认态、B10 服务默认总表、C10 QuickStart 卡片、C11 USB 页、C12 通知页、C13 错误输入、C14 Tailscale、D7 cron 持久、E12 通知队列+mock、E13 reachability、G1/G2 守护自恢复、G3 通知队列上限、G4 safereboot 存活、G5 IPTV 迁移、G6 USB 切换、G7 单 WAN 反向断言、H7 QuickStart 停用/恢复、H8 netpolicy+tc、H11 USB 内部、H12 通知内部 |
| 环境适配 | 全部“guest reboot”改为 kill QEMU 冷启动（QEMU 下 guest reboot 会挂死）；ttyd 用例前置清理手动实例；Samba 用例需 445 转发 |

### 0.8 执行顺序与依赖

```text
A1 → A2 → A3 → A4 → A5
  → B1 → B2 → B3 → B4 → B5 → B6 → B7 → B8 → B9 → B10
      → C1 → C2 → C3 → C4 → C5 → C6 → C7 → C8 → C9 → C10 → C11 → C12 → C13 → C14
          → D1（冷启动）→ D2 → D3 → D4 → D5 → D6 → D7
              → E1 → E2 → E3 → E4 → E5 → E6 → E7 → E8 → E9 → E10 → E11 → E12 → E13 → E14 → E15
                  → F1 → F2 → F3 → F4 → F5 → F6
                      → G1 → G2 → G3 → G4 → G5 → G6 → G7 → G8 → G9
                          → H1 → H2 → H3 → H4 → H5 → H6 → H7 → H8 → H9 → H10 → H11 → H12
```

依赖说明：

1. **C 阶段依赖 B**：C2/C4/C5/C8 的修改是 D1 持久化的输入，必须先做。
2. **D1 会冷启动**：之后所有用例在新会话上执行；D1 之前不要做 E/F/G 的临时配置。
3. **E2（ttyd）会改 UCI 并重启服务**，测完恢复 enable=0；E12/E13 同理恢复配置。
4. **G1/G2 会 kill 守护进程**，放在 E 阶段之后，避免影响 E 阶段服务状态判断。
5. **H7（QuickStart 停用）会写防火墙规则**，必须在 F2/F3 之后做，做完立即恢复。
6. **H8（netpolicy）与 H7 不能同时启用**（同一接口策略冲突，见 LAN_CONTROL §8.3）。
7. 任何用例失败后先记录证据再继续；不要在同一阶段内“修好再测”，修复统一在阶段结束后进行并重跑该阶段。

---

## 附录 A：v1 → v2 用例映射（可追溯）

| v1 用例 | v2 处理 | v2 用例 |
|---|---|---|
| A1–A4 | 保留并更新基线 | A1–A4（新增 A5） |
| B1–B8 | 保留，B6 删 mwan3/wanb 项 | B1–B8（新增 B9/B10） |
| C1–C6 | 保留 | C1–C6 |
| C7 mwan3 策略页 | 删除（单 WAN） | — |
| C8 wanb 路由表 | 删除（单 WAN） | — |
| C9 iStore 四标签 | 保留 | C7 |
| C10 定时备份页 | 保留 | C8 |
| C11 固件更新磁贴 | 保留 | C9 |
| C12 错误输入 | 保留 | C13 |
| — | 新增 QuickStart 卡片 | C10 |
| — | 新增 USB 页 | C11 |
| — | 新增通知页 | C12 |
| — | 新增 Tailscale 页 | C14 |
| D1–D3 | 保留（D1 改冷启动） | D1–D3 |
| D4 mwan3 重启 | 删除 | — |
| D5 备份文件 | 保留 | D4 |
| D6 uci-default | 保留 | D5 |
| — | 新增 USB 持久 | D6 |
| — | 新增 cron 持久 | D7 |
| E1 SSH | 保留 | E1 |
| E2 Docker | 保留 | E3 |
| E3 OpenClash | 保留 | E4 |
| E4 ttyd | **升级为功能级 + 归因标准** | E2 |
| E5 SmartDNS | 保留并功能化 | E5 |
| E6 DDNS | 保留（单 WAN 调整） | E6 |
| E7 DDNSTO/frps | 保留 | E7 |
| E8 aria2/hd-idle/nlbwmon | aria2 独立；nlbwmon 升级 | E8 / H9 |
| E9 taskplan | 保留 | E9 |
| E10 备份完整性 | 保留 | E14 |
| E11 恢复安全 | 保留 | E15 |
| E12 服务默认总表 | 前移为默认态 | B10 |
| — | 新增 Samba 实际读写 | E10 |
| — | 新增 UPnP 实际映射 | E11 |
| — | 新增通知 mock POST | E12 |
| — | 新增 reachability | E13 |
| F1/F2 wanb 断链 | 删除，替换为单 WAN 断链 | F1 |
| F3 多客户端分流 | 删除（单 WAN） | — |
| F4 防火墙重启 | 保留 | F2 |
| F5 备份恢复安全 | 保留 | F6 |
| F6 并发 | 保留 | F4 |
| F7 错误配置 | 保留 | F5 |
| — | 新增网络重载 | F3 |
| G1–G6 | 保留 | G8/G9（NAT/PID/日志） |
| — | 新增双守护自恢复 | G1/G2 |
| — | 新增通知队列上限 | G3 |
| — | 新增 safereboot 存活 | G4 |
| — | 新增 IPTV 迁移 | G5 |
| — | 新增 USB 切换 | G6 |
| — | 新增单 WAN 反向断言 | G7 |
| H1/H2 mwan3 | 删除 | — |
| H3 FullCone | 保留 | H1 |
| H4 OpenClash API | 保留 | H2 |
| H5 Docker 配置源 | 保留 | H3 |
| H6 备份脚本 | 保留 | H4 |
| H7 iStore+ttyd | 保留 | H5 |
| H8 SmartDNS 链路 | 保留 | H6 |
| H9 首启保障 | 保留 | H10 |
| — | 新增 QuickStart 停用/恢复 | H7 |
| — | 新增 netpolicy+tc | H8 |
| — | 新增 nlbwmon 数据 | H9 |
| — | 新增 USB 内部 | H11 |
| — | 新增通知内部 | H12 |

---

## 1. 阶段 A：产物验证（A1–A5）

### A1 产物存在与 SHA256

- 前置：本地构建成功（`make -j10` 退出码 0）。
- 步骤：
  ```sh
  D=/tmp/opencode/s20p-wrt_release/owrt/bin/targets/mediatek/filogic
  ART=$D/immortalwrt-mediatek-filogic-supergateway_s20p-squashfs-sysupgrade.bin
  MAN=$D/immortalwrt-mediatek-filogic.manifest
  ls -lh "$ART" "$MAN"; sha256sum "$ART"
  ```
- 精确预期：两个文件均存在（**manifest 不在 sysupgrade 包内，与 .bin 并列**）；大小为 218 MB；SHA256 = `584fcba1bc94198a18255f511a75afa46722d0b0f9c0b6a3268e20b868dfa578`。
- 判定：文件缺失或 SHA 不符 → FAIL，停止后续（防止测到旧产物）。
- 证据：`A1_artifact.txt`。
- 失败动作：检查 `owrt/bin/targets/...` 时间戳；重新 `make -j10`（只允许一个 make 实例）。

### A2 镜像格式与大小

- 前置：A1 PASS。
- 步骤：
  ```sh
  file "$ART"; tar -tvf "$ART" | head -20
  ```
- 精确预期：`POSIX tar archive`；内含 `sysupgrade-supergateway_s20p/`、`kernel`、`root`、`CONTROL`；大小 > 100 MB。
- 判定：不是 tar 或 < 100 MB → FAIL。
- 证据：`A2_format.txt`。
- 失败动作：记录命令输出与文件时间戳；产物缺失/哈希不符时停止后续并重建。


### A3 manifest 严格校验（单 WAN 包集）

- 前置：A1 PASS。
- 步骤：
  ```sh
  MAN=/tmp/opencode/s20p-wrt_release/owrt/bin/targets/mediatek/filogic/immortalwrt-mediatek-filogic.manifest
  # manifest 是独立文件，不在 sysupgrade 包内
  for p in base-files busybox dropbear firewall4 uhttpd dnsmasq-full odhcpd-ipv6only \
    luci luci-base luci-app-quickstart quickstart quickstart-netpolicy \
    luci-app-store luci-app-openclash mihomo-meta luci-app-dockerman dockerd docker \
    tailscale luci-app-tailscale-community \
    frps ddnsto luci-app-ddns ddns-scripts luci-app-taskplan \
    luci-app-samba4 samba4-server luci-app-smartdns smartdns udpxy igmpproxy \
    aria2 luci-app-aria2 hd-idle luci-app-hd-idle nlbwmon luci-app-nlbwmon \
    ttyd luci-app-ttyd fullconenat-sonic luci-app-upnp miniupnpd-nftables \
    python3 smartmontools curl ca-bundle block-mount \
    kmod-usb-core kmod-usb-xhci-hcd kmod-usb-xhci-mtk luci-app-eqos; do
    grep -q "^${p} " "$MAN" || echo "MISSING $p"
  done
  grep -E '^mwan3 |^luci-app-mwan3 |^mwan3' "$MAN" && echo "UNEXPECTED mwan3"
  ```
- 精确预期：无 `MISSING`；无 `UNEXPECTED mwan3`。（本清单已用 v1.0.2 真实 manifest 逐项核对，0 缺失。）
- 判定：任一不符 → FAIL，停止启动测试。
- 证据：`A3_manifest.txt`。
- 失败动作：检查 `.config` / `custom_feed.sh` / `deconfig` 片段；补包后重构建。

### A4 关键补丁与版本锚点

- 前置：A3 PASS。
- 步骤：
  ```sh
  R2=$(mktemp -d); tar -xf "$ART" -C "$R2"
  ROOT="$R2/sysupgrade-supergateway_s20p/root"
  # ttyd libuv 补丁锚点（BACKLOG E4/H7）
  unsquashfs -cat "$ROOT" usr/bin/ttyd 2>/dev/null | strings | grep -c uv_run
  # 新增组件版本
  grep -E '^(quickstart|quickstart-netpolicy|luci-app-quickstart) ' "$MAN"
  # 覆盖层关键文件存在性
  for f in etc/init.d/igmpproxy-guard etc/init.d/tailscale-route-guard \
           etc/init.d/usb-mode etc/init.d/iptv-private etc/init.d/taskplan \
           usr/bin/usb-mode usr/bin/notify.sh usr/bin/reachability-check \
           usr/sbin/tailscale-route-guard usr/bin/igmpproxy-guard; do
    unsquashfs -cat "$ROOT" "$f" >/dev/null 2>&1 && echo "OK $f" || echo "MISSING $f"
  done
  ```
- 精确预期：`uv_run` 计数 ≥ 1；quickstart 版本非空；全部 `OK`，无 `MISSING`。
- 判定：`uv_run` 为 0 → FAIL（ttyd 回归）；任一文件缺失 → FAIL。
- 证据：`A4_anchors.txt`。
- 失败动作：记录命令输出与文件时间戳；产物缺失/哈希不符时停止后续并重建。


### A5 rootfs 内容与旧文件清理

- 前置：A2 PASS。
- 步骤：
  ```sh
  # 旧双 WAN 残留必须不存在
  for f in etc/hotplug.d/iface/99-wanb-mwan3-route etc/init.d/mwan3-pre \
           etc/uci-defaults/89-mwan3-pre-enable; do
    unsquashfs -cat "$ROOT" "$f" >/dev/null 2>&1 && echo "STALE $f" || echo "CLEAN $f"
  done
  # 新增 LuCI 页面/ACL/菜单
  for f in www/luci-static/resources/view/usb-mode.js \
           www/luci-static/resources/view/notify.js \
           usr/share/luci/menu.d/luci-app-usb-mode.json \
           usr/share/luci/menu.d/luci-app-notify.json \
           usr/share/rpcd/acl.d/luci-app-usb-mode.json \
           usr/share/rpcd/acl.d/luci-app-notify.json \
           etc/crontabs/root etc/rc.local etc/sysupgrade.conf; do
    unsquashfs -cat "$ROOT" "$f" >/dev/null 2>&1 && echo "OK $f" || echo "MISSING $f"
  done
  # cron 关键行
  unsquashfs -cat "$ROOT" etc/crontabs/root 2>/dev/null | grep -E 'safereboot|notify.sh --flush|netguard'
  # sysupgrade 备份清单
  unsquashfs -cat "$ROOT" etc/sysupgrade.conf 2>/dev/null | grep -E '/etc/notify.conf|/opt/share/iptv'
  ```
- 精确预期：三个旧文件均 `CLEAN`；9 个新文件均 `OK`；cron 含 `safereboot-daily`、`notify.sh --flush`、`netguard-v3`；sysupgrade.conf 含 `/etc/notify.conf` 与 `/opt/share/iptv`。
- 判定：任一 `STALE`/`MISSING` → FAIL。
- 证据：`A5_rootfs.txt`。

- 失败动作：记录命令输出与文件时间戳；产物缺失/哈希不符时停止后续并重建。

---


## 2. 阶段 B：冷启动与默认状态（B1–B10）

### B1 生成 s20p 布局 eMMC

- 前置：A2 PASS；`/tmp/opencode/make-s20p-emmc.sh` 可用。
- 步骤：
  ```sh
  /tmp/opencode/make-s20p-emmc.sh "$ART"
  ls -lh /tmp/opencode/router-emulator/emmc-v102/s20p.emmc.img
  ```
- 精确预期：rc=0；镜像 1024 MB；日志含 boot0/boot1 4 MB 与 user area 1016 MB。
- 判定：rc≠0 或大小不符 → FAIL。
- 证据：`B1_emmc.txt`。
- 失败动作：保存串口/`logread`/`dmesg` 与状态输出；按启动、网络、服务三层定位；环境问题标 PARTIAL。


### B2 冷启动模拟器

- 前置：B1 PASS；无残留 QEMU/端口占用（`ss -ltn | grep -E '28080|28022'` 为空）。
- 步骤：
  ```sh
  pkill -f 'qemu-system-aarch64.*emmc-v102' 2>/dev/null; sleep 3
  cd /tmp/opencode/router-emulator
  ./emulator.sh -P clx-s20p-v102 -w user -l user -L logs \
    -S work/s20p-console.sock -m work/s20p-monitor.sock
  ```
- 精确预期：控制台出现 `BROM: eMMC boot`、`BL2`、`U-Boot`、Linux kernel 命令行、登录提示；无 panic。
- 判定：90 秒无登录提示 → FAIL，查 `logs/console_*.log`。
- 注意：这是**全新 eMMC**，不复用旧配置；不使用 guest `reboot`（会挂死 QEMU）。
- 证据：`B2_console.txt`（console 日志前 200 行）。
- 失败动作：保存串口/`logread`/`dmesg` 与状态输出；按启动、网络、服务三层定位；环境问题标 PARTIAL。


### B3 LuCI / SSH 入口

- 前置：模拟器 preset `clx-s20p-v102` 已启动；上一用例通过（B1/B2 除外）。

- 步骤：
  ```sh
  L /
  R 'echo up; cut -d. -f1 /proc/uptime'
  ```
- 精确预期：`200`；SSH 输出 `up` 与 uptime 数字。
- 判定：任一失败 → FAIL。
- 证据：`B3_entry.txt`。
- 失败动作：保存串口/`logread`/`dmesg` 与状态输出；按启动、网络、服务三层定位；环境问题标 PARTIAL。


### B4 内核与挂载

- 前置：模拟器 preset `clx-s20p-v102` 已启动；上一用例通过（B1/B2 除外）。

- 步骤：
  ```sh
  R 'uname -r; cat /proc/mounts | grep -E "overlay|squashfs|/rom"'
  ```
- 精确预期：`6.18.60`；含 `overlayfs:/overlay on /` 与 `/rom` squashfs；`/overlay` 为 ext4/mmcblk0p5。
- 判定：内核版本不符或 overlay 未挂 → FAIL。
- 证据：`B4_kernel.txt`。
- 失败动作：保存串口/`logread`/`dmesg` 与状态输出；按启动、网络、服务三层定位；环境问题标 PARTIAL。


### B5 致命日志（首启）

- 前置：模拟器 preset `clx-s20p-v102` 已启动；上一用例通过（B1/B2 除外）。

- 步骤：
  ```sh
  R 'dmesg | grep -iE "panic|oom|segfault|call trace"'
  R 'logread | grep -iE "panic|crash loop|segfault|killed process"'
  ```
- 精确预期：两条命令输出均为空。
- 判定：非空 → FAIL，归档完整日志。
- 证据：`B5_fatal.txt`。
- 失败动作：保存串口/`logread`/`dmesg` 与状态输出；按启动、网络、服务三层定位；环境问题标 PARTIAL。


### B6 关键默认状态（单 WAN 版）

- 前置：模拟器 preset `clx-s20p-v102` 已启动；上一用例通过（B1/B2 除外）。

- 步骤：
  ```sh
  R 'echo offload=$(uci get firewall.@defaults[0].flow_offloading)/$(uci get firewall.@defaults[0].flow_offloading_hw)'
  R 'echo fullcone=$(uci get firewall.@defaults[0].fullcone)'
  R 'echo flow_rules=$(nft list ruleset 2>/dev/null | grep -c "flow add")'
  R 'echo ttyd=$(uci get ttyd.@ttyd[0].enable); echo renderer=$(uci get ttyd.@ttyd[0].client_option)'
  R 'echo smartdns=$(uci get smartdns.@smartdns[0].enabled); echo servers=$(uci -q show smartdns | grep -c =server)'
  R 'echo mihomo=$(test -x /usr/bin/mihomo && echo yes || echo no); readlink /etc/openclash/core/clash_meta'
  R 'echo usb_mode=$(uci get usb_mode.main.mode)'
  R 'echo reach_interval=$(uci get reachability.config.interval); echo reach_sites=$(uci show reachability | grep -c "=site$")'
  R 'echo quickstart_netpolicy=$(uci get quickstart-netpolicy.main.enabled 2>/dev/null || echo absent)'
  ```
- 精确预期（v1.0.2 基线）：
  ```
  offload=0/0
  fullcone=1
  flow_rules=0
  ttyd=0
  renderer=rendererType=dom
  smartdns=0
  servers=2
  mihomo=yes
  /usr/bin/mihomo
  usb_mode=usb3
  reach_interval=300
  reach_sites>=5
  quickstart_netpolicy=0
  ```
- 判定：任一不符 → FAIL。**offload=0/0 与 flow_rules=0 是 93 脚本生效的核心判据。**
- 证据：`B6_defaults.txt`。
- 失败动作：检查 `/etc/uci-defaults/93-firewall-offload-off` 是否执行；若 flow_rules≠0，`/etc/init.d/firewall restart` 后复测。

### B7 uci-defaults 执行痕迹

- 前置：模拟器 preset `clx-s20p-v102` 已启动；上一用例通过（B1/B2 除外）。

- 步骤：
  ```sh
  R 'ls -la /etc/uci-defaults/ 2>/dev/null'
  R 'grep -l "usb_mode\|iptv-private\|ysp-live" /etc/uci-defaults/* 2>/dev/null || echo "all executed"'
  ```
- 精确预期：目录为空或仅剩未执行项；`97-iptv-private-enable`、`98-ysp-live-enable`、`99-usb-mode-enable`、`93-firewall-offload-off` 均已执行移除。
- 判定：关键脚本仍存在 → FAIL（首启未完成）。
- 证据：`B7_uci_defaults.txt`。
- 失败动作：保存串口/`logread`/`dmesg` 与状态输出；按启动、网络、服务三层定位；环境问题标 PARTIAL。


### B8 首启网络（单 WAN）

- 前置：模拟器 preset `clx-s20p-v102` 已启动；上一用例通过（B1/B2 除外）。

- 步骤：
  ```sh
  R 'ip -4 -br addr show br-lan; ip route show default'
  R 'uci show network | grep -E "lan.ipaddr|wan.proto|wan.device"'
  R 'ubus call network.interface dump | jsonfilter -e "@.interface[*].interface"'
  ```
- 精确预期：br-lan `192.168.1.1/24`；默认路由 `default via 10.0.2.2 dev eth1`；wan proto=dhcp；接口列表含 `lan`、`wan`、`wan6`，**不含 `wanb`**。
- 判定：出现 wanb 或默认路由缺失 → FAIL。
- 证据：`B8_network.txt`。
- 失败动作：保存串口/`logread`/`dmesg` 与状态输出；按启动、网络、服务三层定位；环境问题标 PARTIAL。


### B9 USB 速率默认态

- 前置：B6 PASS。
- 步骤：
  ```sh
  R '/usr/bin/usb-mode status; /etc/init.d/usb-mode status'
  R 'for d in /sys/bus/usb/devices/*; do [ -f "$d/speed" ] && echo "$d speed=$(cat $d/speed)"; done'
  R 'P=$(ls /sys/bus/usb/devices/usb2/*/usb2-port*/disable 2>/dev/null | head -1); echo path=$P disable=$(cat $P 2>/dev/null)'
  ```
- 精确预期：`mode=usb3 port_disable=0 speed=5000Mbps`（模拟器 US3 端口存在时）；`disable=0`；无 `usb2` 端口禁用。
- 判定：默认非 usb3、或 `disable=1` → FAIL。
- 证据：`B9_usb_default.txt`。
- 失败动作：保存串口/`logread`/`dmesg` 与状态输出；按启动、网络、服务三层定位；环境问题标 PARTIAL。


### B10 服务默认状态总表

- 前置：模拟器 preset `clx-s20p-v102` 已启动；上一用例通过（B1/B2 除外）。

- 步骤：
  ```sh
  R 'for s in network firewall dnsmasq odhcpd quickstart quickstart-netpolicy \
    dockerd openclash aria2 smartdns ttyd hd-idle nlbwmon igmpproxy udpxy \
    frps ddnsto samba4 taskplan usb-mode iptv-private ysp-live \
    igmpproxy-guard tailscale-route-guard; do
      printf "%-24s %s\n" "$s" "$(/etc/init.d/$s status 2>&1 | head -1)"; done'
  ```
- 精确预期（默认态）：
  - 核心：`network/firewall/dnsmasq/odhcpd/quickstart/dockerd/nlbwmon/samba4/frps` running。
  - 默认关闭（允许 `active with no instances` 或 disabled）：`openclash/aria2/smartdns/ttyd/hd-idle/igmpproxy/udpxy/ddnsto/taskplan/quickstart-netpolicy`。
  - 守护：`igmpproxy-guard`、`tailscale-route-guard` 必须 running（v1.0.2 新增，启动后 60–90 秒内就绪）。
  - `usb-mode` 输出 `mode=usb3...`；`iptv-private` 输出 `enabled`。
- 判定：核心服务未运行、或两个守护未 running → FAIL。
- 证据：`B10_services.txt`。

- 失败动作：保存串口/`logread`/`dmesg` 与状态输出；按启动、网络、服务三层定位；环境问题标 PARTIAL。

---


## 3. 阶段 C：LuCI 界面与卡片（C1–C14）

> 通用：优先真实浏览器（Playwright/人工），无头不可用时用 `ubus call session login` 取 SID + curl 验证页面 200 + UCI/进程/规则四层证据。**只测 200 不算 PASS。**

### C1 登录

- 前置：B3 LuCI 入口可用；浏览器/curl 与登录态可用。

- 步骤：`page.goto('http://127.0.0.1:28080/cgi-bin/luci/')` → root / 空密码 → 提交。
- 精确预期：跳转 `/cgi-bin/luci/admin/quickstart`（或 `/admin/status/overview`）；无登录错误；菜单完整。
- 判定：仍在登录页 → FAIL。
- 证据：`C1_login.png`。
- 失败动作：保存页面截图/HTTP 状态/UCI 输出；UI 不可用时用后端接口复核并标 PARTIAL。


### C2 系统信息修改

- 前置：B3 LuCI 入口可用；浏览器/curl 与登录态可用。

- 步骤：`系统 → 系统`：主机名 `S20P-TEST`、时区 `Asia/Shanghai`、NTP `ntp.aliyun.com` → 保存并应用。
- 验证：
  ```sh
  R 'uci get system.@system[0].hostname; uci get system.@system[0].timezone; uci get system.@system[0].ntpserver'
  R 'cat /proc/sys/kernel/hostname'
  ```
- 精确预期：`S20P-TEST`、`Asia/Shanghai`（或 CST-8）、含 `ntp.aliyun.com`；内核 hostname 同步。
- 判定：任一不符 → FAIL。
- 证据：`C2_system.png` + `C2_system.txt`。
- 失败动作：保存页面截图/HTTP 状态/UCI 输出；UI 不可用时用后端接口复核并标 PARTIAL。


### C3 网络接口查看（单 WAN）

- 前置：B3 LuCI 入口可用；浏览器/curl 与登录态可用。

- 步骤：`网络 → 接口`，逐个查看 LAN/WAN/WAN6。
- 验证：`R 'ubus call network.interface dump | jsonfilter -e "@.interface[*].interface"'`
- 精确预期：含 `lan`、`wan`、`wan6`；页面无报错；**无 wanb 项**。
- 判定：出现 wanb 或页面 <ipsec-port> → FAIL。
- 证据：`C3_interfaces.png`。
- 失败动作：保存页面截图/HTTP 状态/UCI 输出；UI 不可用时用后端接口复核并标 PARTIAL。


### C4 防火墙规则新增

- 前置：B3 LuCI 入口可用；浏览器/curl 与登录态可用。

- 步骤：`网络 → 防火墙 → 通信规则 → 添加`：名称 `TEST-ICMP`、协议 ICMP、源区域 wan、动作 ACCEPT → 保存应用。
- 验证：
  ```sh
  R 'uci show firewall | grep -A5 TEST-ICMP'
  R 'fw4 check && echo fw4_ok'
  R 'nft list chain inet fw4 input | grep -c TEST-ICMP'
  ```
- 精确预期：UCI 含 `name='TEST-ICMP'`、`proto='icmp'`、`src='wan'`、`target='ACCEPT'`；`fw4_ok`；nft 链可见（计数 ≥1 或规则名映射）。
- 判定：缺字段或 fw4 check 失败 → FAIL。
- 证据：`C4_firewall.png`。
- 失败动作：保存页面截图/HTTP 状态/UCI 输出；UI 不可用时用后端接口复核并标 PARTIAL。


### C5 DHCP 静态租约

- 前置：B3 LuCI 入口可用；浏览器/curl 与登录态可用。

- 步骤：`网络 → DHCP/DNS → 静态地址分配 → 添加`：MAC `02:11:22:33:44:55`，IP `192.168.1.100` → 保存。
- 验证：`R 'uci show dhcp | grep -i 02:11'`
- 精确预期：含 MAC 与 `192.168.1.100`；dnsmasq running。
- 判定：不符 → FAIL。
- 证据：`C5_dhcp.png`。
- 失败动作：保存页面截图/HTTP 状态/UCI 输出；UI 不可用时用后端接口复核并标 PARTIAL。


### C6 网络诊断

- 前置：B3 LuCI 入口可用；浏览器/curl 与登录态可用。

- 步骤：`网络 → 诊断`，ping `10.0.2.2` 与 `www.baidu.com`。
- 精确预期：页面显示 0% 丢包或明确失败原因（DNS 环境限制可注明）；不是空白/<ipsec-port>。
- 判定：<ipsec-port> 或空白 → FAIL；仅 DNS 失败且 WAN IP 可达 → PARTIAL（环境）。
- 证据：`C6_diag.png`。
- 失败动作：保存页面截图/HTTP 状态/UCI 输出；UI 不可用时用后端接口复核并标 PARTIAL。


### C7 iStore 四标签

- 前置：B3 LuCI 入口可用；浏览器/curl 与登录态可用。

- 步骤：进入 `/cgi-bin/luci/admin/store/`，依次点 `已安装`、`全部软件`、`手动安装`、`维护`，各等 2 秒。
- 精确预期：四页均加载；`全部软件` 有列表；无 `读取失败`/`<ipsec-port>`/`connect failed`；Cards 接口返回 200 且含 `plugin.reachability`、`plugin.tailscale`：
  ```sh
  SID=$(R 'ubus call session login "{\"username\":\"root\",\"password\":\"\"}"' | R 'jsonfilter -e @.ubus_rpc_session' ...)
  curl --noproxy '*' -s -H "Cookie: sysauth_http=$SID" http://127.0.0.1:28080/cgi-bin/luci/istore/home/v1/cards/
  ```
- 判定：任一标签报错或 Cards 接口 <ipsec-port> → FAIL。
- 证据：`C7_istore.png` + `C7_cards.json`。
- 失败动作：保存页面截图/HTTP 状态/UCI 输出；UI 不可用时用后端接口复核并标 PARTIAL。


### C8 定时备份页

- 前置：B3 LuCI 入口可用；浏览器/curl 与登录态可用。

- 步骤：进入 `/cgi-bin/luci/admin/system/routerbackup`；修改 `subdir=router-backup-test` 并保存。
- 验证：`R 'uci get backup.main.subdir'`
- 精确预期：页面字段 `enabled/target/subdir/keep` 存在，按钮带 token；保存后 `router-backup-test`。
- 判定：保存不生效或缺 token → FAIL。
- 证据：`C8_backup.png`。
- 失败动作：保存页面截图/HTTP 状态/UCI 输出；UI 不可用时用后端接口复核并标 PARTIAL。


### C9 固件更新磁贴

- 前置：B3 LuCI 入口可用；浏览器/curl 与登录态可用。

- 步骤：QuickStart 首页等 9 秒渲染 → 点 `备份与更新`。
- 精确预期：`href='/cgi-bin/luci/admin/system/flash'`；点击后页面含“系统升级/固件升级”。
- 判定：404 或 href 不符 → FAIL。
- 证据：`C9_flash.png`。
- 失败动作：保存页面截图/HTTP 状态/UCI 输出；UI 不可用时用后端接口复核并标 PARTIAL。


### C10 QuickStart 首页与双卡片

- 前置：quickstart running；reachability/tailscale 插件已注册。
- 步骤：
  ```sh
  SID=...  # 会话
  curl -s -H "Cookie: sysauth_http=$SID" http://127.0.0.1:28080/cgi-bin/luci/admin/services/reachability/card/summary
  curl -s -H "Cookie: sysauth_http=$SID" http://127.0.0.1:28080/cgi-bin/luci/admin/services/tailscale/card/summary
  ```
- 精确预期：
  - reachability JSON 含 `checkedAt`、`interval`、`sites[]`，每个 site 有 `id/name/short/code/latency/status`；至少 5 个站点；可访问站点 `status=ok`、`code=200`。
  - tailscale JSON 含 `online`、`total`、`peers`、`status`（未登录时 `logout` 可接受）。
  - 首页卡片渲染出两张卡（截图）。
- 判定：任一接口 404/<ipsec-port> 或 JSON 缺字段 → FAIL。
- 证据：`C10_cards.json` + `C10_home.png`。
- 失败动作：保存页面截图/HTTP 状态/UCI 输出；UI 不可用时用后端接口复核并标 PARTIAL。


### C11 USB 速率页

- 前置：B3 LuCI 入口可用；浏览器/curl 与登录态可用。

- 步骤：`系统 → USB 速率`（`/cgi-bin/luci/admin/system/usb-mode`）。
- 精确预期：页面 200；显示当前模式（usb3/usb2/auto）与端口禁用状态；切换控件可用；保存后 `uci get usb_mode.main.mode` 变化（实际切换在 G6 验）。
- 判定：404/<ipsec-port> 或保存不写 UCI → FAIL。
- 证据：`C11_usb_page.png`。
- 失败动作：保存页面截图/HTTP 状态/UCI 输出；UI 不可用时用后端接口复核并标 PARTIAL。


### C12 通知渠道页

- 前置：B3 LuCI 入口可用；浏览器/curl 与登录态可用。

- 步骤：`系统 → 通知渠道`（`/cgi-bin/luci/admin/system/notify`）。
- 精确预期：页面 200；字段 WEBHOOK_URL/GAP/GAP_CRIT；`保存并发送测试` 按钮存在；保存后 `/etc/notify.conf` 内容正确（权限 600）。
- 判定：404/<ipsec-port> 或保存不写文件 → FAIL。
- 证据：`C12_notify_page.png`。
- 失败动作：保存页面截图/HTTP 状态/UCI 输出；UI 不可用时用后端接口复核并标 PARTIAL。


### C13 错误输入处理

- 前置：B3 LuCI 入口可用；浏览器/curl 与登录态可用。

- 步骤：防火墙规则填非法 IP `999.1.1.1` 或端口 `70000`，提交。
- 精确预期：LuCI 显示校验错误；`uci show firewall | grep 999.1.1.1` 为空；`fw4 check` 通过（非法规则被跳过）。
- 判定：非法值被写入并生效 → FAIL。
- 证据：`C13_invalid.png` + `C13_fw4check.txt`。
- 失败动作：保存页面截图/HTTP 状态/UCI 输出；UI 不可用时用后端接口复核并标 PARTIAL。


### C14 Tailscale 页与流量页

- 前置：B3 LuCI 入口可用；浏览器/curl 与登录态可用。

- 步骤：`VPN → Tailscale` 与 `VPN → Tailscale 流量`。
- 精确预期：两页 200；Tailscale 页显示登录状态/节点；流量页有总流量图与窗口选择（2–30 分钟）；未登录时显示明确提示而非 <ipsec-port>。
- 判定：任一页 404/<ipsec-port> → FAIL。
- 证据：`C14_tailscale.png`。

- 失败动作：保存页面截图/HTTP 状态/UCI 输出；UI 不可用时用后端接口复核并标 PARTIAL。

---


## 4. 阶段 D：持久化（D1–D7）

### D1 UCI 配置持久化（冷启动）

- 前置：C2/C4/C5/C8 已修改并保存。
- 步骤：
  ```sh
  R 'sha256sum /etc/config/system /etc/config/firewall /etc/config/dhcp /etc/config/backup > /tmp/before.sha'
  # 冷启动：kill QEMU，保留 eMMC 镜像，重新 emulator.sh（不重建 eMMC）
  pkill -f 'qemu-system-aarch64.*emmc-v102'; sleep 3
  cd /tmp/opencode/router-emulator && ./emulator.sh -P clx-s20p-v102 -w user -l user -L logs -S work/s20p-console.sock -m work/s20p-monitor.sock &
  # 等 SSH
  R 'sha256sum -c /tmp/before.sha'
  R 'uci get system.@system[0].hostname; uci show firewall | grep TEST-ICMP; uci get backup.main.subdir'
  ```
- 精确预期：checksum 全部 OK；`S20P-TEST`、`TEST-ICMP`、`router-backup-test` 均保留。
- 判定：任一丢失 → FAIL。
- 注意：**不要重建 eMMC**；guest `reboot` 会挂死，必须冷启动。
- 证据：`D1_persist.txt`。
- 失败动作：冷启动后逐项比对 UCI/文件/服务；丢失项记 FAIL 并检查 overlay/uci-defaults。


### D2 网络重载

- 前置：对应阶段 C/E 的配置已写入并 commit；允许冷启动（禁止 guest reboot）。

- 步骤：`R '/etc/init.d/network reload; sleep 3; ip -4 -br addr show br-lan; ip route show default'`
- 精确预期：br-lan 仍 `192.168.1.1/24`；默认路由仍在；无接口消失。
- 判定：接口丢失或默认路由消失 → FAIL。
- 证据：`D2_reload.txt`。
- 失败动作：冷启动后逐项比对 UCI/文件/服务；丢失项记 FAIL 并检查 overlay/uci-defaults。


### D3 防火墙重启与 offload 结论

- 前置：对应阶段 C/E 的配置已写入并 commit；允许冷启动（禁止 guest reboot）。

- 步骤：
  ```sh
  R 'uci set firewall.@defaults[0].flow_offloading=1; uci commit firewall; fw4 reload; nft list ruleset | grep -c "flow add"'
  R '/etc/init.d/firewall restart; nft list ruleset | grep -c "flow add"'
  R 'uci set firewall.@defaults[0].flow_offloading=0; uci commit firewall; /etc/init.d/firewall restart'
  R 'nft list ruleset | grep -c "flow add"'
  ```
- 精确预期（2026-12-07 实测修正）：`flow_offloading=1/1` + `fw4 reload` → `flow add=2`；配置仍为 1 时 `firewall restart` → **仍为 2**（不是 0）；改为 `0/0` + `firewall restart` → `0`；最终 UCI 必须为 `0/0`。
- 判定：设置为 0/0 并 `firewall restart` 后计数非 0 → FAIL。
- 结论固化（v1 已修正）：运行时切换 offload 必须 `firewall restart`，`fw4 reload` 不可靠。
- 证据：`D3_offload.txt`。
- 失败动作：冷启动后逐项比对 UCI/文件/服务；丢失项记 FAIL 并检查 overlay/uci-defaults。


### D4 备份文件持久化

- 前置：对应阶段 C/E 的配置已写入并 commit；允许冷启动（禁止 guest reboot）。

- 步骤：
  ```sh
  R 'ls -t /mnt/sda1/router-backup/config-*.tar.gz 2>/dev/null | head -3'
  # 冷启动后复查
  ```
- 精确预期：至少 1 个备份文件；冷启动后仍在（U 盘挂载未丢）。
- 判定：文件丢失 → FAIL（检查 target 是否为持久挂载点）。
- 证据：`D4_backup_files.txt`。
- 失败动作：冷启动后逐项比对 UCI/文件/服务；丢失项记 FAIL 并检查 overlay/uci-defaults。


### D5 uci-default 不重复执行

- 前置：对应阶段 C/E 的配置已写入并 commit；允许冷启动（禁止 guest reboot）。

- 步骤：冷启动后检查 `R 'ls /etc/uci-defaults/; uci get ttyd.@ttyd[0].enable'`。
- 精确预期：关键脚本不存在；用户设定值未被重置。
- 判定：脚本重新出现或配置被重置 → FAIL。
- 证据：`D5_uci_defaults.txt`。
- 失败动作：冷启动后逐项比对 UCI/文件/服务；丢失项记 FAIL 并检查 overlay/uci-defaults。


### D6 USB 模式持久化

- 前置：对应阶段 C/E 的配置已写入并 commit；允许冷启动（禁止 guest reboot）。

- 步骤：
  ```sh
  R '/usr/bin/usb-mode apply usb2; /usr/bin/usb-mode status'
  # 冷启动后
  R 'uci get usb_mode.main.mode; /usr/bin/usb-mode status'
  ```
- 精确预期：切换后 UCI=`usb2`；冷启动后仍 `usb2`，status 显示 `port_disable=1`；再切回 usb3 恢复正常。
- 判定：重启后恢复 usb3（未持久化）→ FAIL。
- 证据：`D6_usb_persist.txt`。
- 失败动作：冷启动后逐项比对 UCI/文件/服务；丢失项记 FAIL 并检查 overlay/uci-defaults。


### D7 cron 持久化（含 safereboot）

- 前置：对应阶段 C/E 的配置已写入并 commit；允许冷启动（禁止 guest reboot）。

- 步骤：
  ```sh
  R 'cat /etc/crontabs/root'
  R '/etc/init.d/autoreboot start; sleep 2; grep -c "safereboot-daily" /etc/crontabs/root'
  # 冷启动后
  R 'grep "safereboot-daily" /etc/crontabs/root'
  ```
- 精确预期：cron 含 `safereboot-daily`、`notify.sh --flush`、`netguard-v3`；autoreboot 启动后行数仍为 1（标签不再被误删）；冷启动后仍在。
- 判定：safereboot 行被 autoreboot 删除或冷启动后丢失 → FAIL。
- 证据：`D7_cron.txt`。

- 失败动作：冷启动后逐项比对 UCI/文件/服务；丢失项记 FAIL 并检查 overlay/uci-defaults。

---


## 5. 阶段 E：服务功能层（E1–E15）

### E1 SSH/dropbear

- 前置：B 阶段启动完成；相关服务已启用/凭据/配置就绪（用例内特别说明除外）。

- 步骤：`R 'ss -ltn | grep ":22"'`；宿主 ssh 执行 `echo ok`。
- 精确预期：`:22 LISTEN`；能执行命令。
- 判定：失败 → 查 dropbear 日志。
- 证据：`E1_ssh.txt`。
- 失败动作：记录进程/端口/配置/数据面证据；功能层不通过不得用状态层替代，记 FAIL/PARTIAL。


### E2 ttyd 真终端（核心用例）

- 前置：清理手动实例；UCI 规范化。
- 步骤：
  ```sh
  R 'ps w | grep "[t]tyd"'          # 记录手动实例 pid
  R 'kill <手动pid> 2>/dev/null; uci set ttyd.@ttyd[0].command=/bin/login; \
     uci set ttyd.@ttyd[0].client_option=rendererType=dom; \
     uci set ttyd.@ttyd[0].enable=1; uci commit ttyd; /etc/init.d/ttyd restart; sleep 2'
  R '/etc/init.d/ttyd status; ss -ltn | grep <ttyd-port>; ps w | grep "[t]tyd"'
  ```
  终端链路（按 ttyd 1.7.7 前端协议）：
  ```text
  ws://127.0.0.1:27681/ws，子协议 tty
  1) 等 token 帧（{"token":...}）
  2) 发 0 + {"columns":120,"rows":40} 初始化
  3) 输入发 0<文本>；输出帧首字符 0=OUTPUT，1=SET_TITLE
  4) 等 OUTPUT 含 "login:" → 发 root\r → 等 "Password:" → 发 \r
  5) 发 echo TTYD_V2_OK > /tmp/ttyd_v2_ok; echo DONE\r
  ```
  验证：
  ```sh
  R 'cat /tmp/ttyd_v2_ok'          # 期望 TTYD_V2_OK
  ```
- 精确预期：init status=running；`:<ttyd-port> LISTEN` 且 pid 与 init 子进程一致；`/tmp/ttyd_v2_ok` 内容正确；WS 收到含 `login:` 的 `0` OUTPUT。
- 判定：按 0.6 归因标准区分：
  - 文件内容正确 + 收到 `login:` OUTPUT → PASS。
  - 只收到 `1/bin/login (OWRT)`、无 OUTPUT、日志 `uv_write: ESRCH`：先确认协议正确；协议正确仍失败 → FAIL（附收帧日志/logread 差分/`/proc/<pid>/cmdline`）。
  - 页面空白但 WS 有 OUTPUT → 记 B-006 渲染问题，不判固件 FAIL。
- 测试后恢复：`R 'uci set ttyd.@ttyd[0].enable=0; uci commit ttyd; /etc/init.d/ttyd stop'`。
- 证据：`E2_ttyd.png` + `E2_ttyd_frames.txt` + `E2_ttyd_logdiff.txt`。

#### E2b ttyd 冷启动自启（2026-12-07 新增发现）

- 前置：E2 已通过；`uci set ttyd.@ttyd[0].enable=1; uci commit ttyd`。
- 步骤：
  ```sh
  R 'ls -l /etc/rc.d/S99ttyd; /etc/init.d/ttyd enabled && echo init_enabled'
  # 冷启动（kill QEMU，重建用同一 eMMC，不手工 start）
  R 'sleep 60; /etc/init.d/ttyd status; ss -ltn | grep <ttyd-port> || echo NO_<ttyd-port>'
  R 'logread | grep -i ttyd | tail -10'
  ```
- 精确预期：S99 链接存在；冷启动后 ttyd 自动 running、<ttyd-port> LISTEN，无需手工 `/etc/init.d/ttyd start`。
- 实测（v1.0.2，2026-12-07）：S99 链接存在、UCI enable=1，但冷启动后 inactive、无 <ttyd-port>；手工 start 后正常 running。疑为 S99 阶段 `br-lan` 未就绪导致 `-i br-lan` 绑定失败。
- 判定：冷启动后未自动监听 → **FAIL**（真问题，非模拟器限制）。
- 修复方向（主会话处理）：init 增加 `procd_set_param respawn 3600 5 0`，或在 `start_service` 前等待 `br-lan` up（`ubus wait_for network.interface.lan`），或改用 `-i 0.0.0.0` 由防火墙限制。
- 证据：`E2b_ttyd_boot.txt`。
- 失败动作：记录进程/端口/配置/数据面证据；功能层不通过不得用状态层替代，记 FAIL/PARTIAL。


### E3 Docker 完整链路

- 前置：B 阶段启动完成；相关服务已启用/凭据/配置就绪（用例内特别说明除外）。

- 步骤：
  ```sh
  R 'docker info --format "{{.DockerRootDir}} {{.Driver}}"'
  R 'docker images'
  # 有本地镜像时起容器；无外网时用 hello-world 或 busybox 本地导入
  R 'docker run -d --name s20p-test -p 8088:<http-port> <本地镜像>'
  R 'wget -q -O /dev/null http://127.0.0.1:8088/ && echo HTTP200'
  R 'docker run --rm -v /etc/hosts:/mnt/h:ro <本地镜像> cat /mnt/h | head -2'
  R 'docker rm -f s20p-test'
  ```
- 精确预期：data-root 在 `/opt/docker`（ext4）；容器启动；`HTTP200`；卷挂载可读；退出清理无残留。
- 判定：容器无法启动或卷不可读 → FAIL；仅 pull 受外网限制 → PARTIAL（注明环境）。
- 证据：`E3_docker.txt`。
- 失败动作：记录进程/端口/配置/数据面证据；功能层不通过不得用状态层替代，记 FAIL/PARTIAL。


### E4 OpenClash + 内置内核

- 前置：B 阶段启动完成；相关服务已启用/凭据/配置就绪（用例内特别说明除外）。

- 步骤：
  ```sh
  R 'ls -l /etc/openclash/core/clash_meta; test -x /usr/bin/mihomo && echo mihomo_ok'
  R '/etc/init.d/openclash status'
  R 'curl -s -o /dev/null -w "%{http_code}" -x http://127.0.0.1:7890 https://www.google.com'
  ```
- 精确预期：软链指向 `/usr/bin/mihomo`；`mihomo_ok`；默认 disabled（设计）；启用后 running、7890 可用（外网受限可 PARTIAL）。
- 判定：内核缺失 → FAIL；外网不可达 → PARTIAL。
- 证据：`E4_openclash.txt`。
- 失败动作：记录进程/端口/配置/数据面证据；功能层不通过不得用状态层替代，记 FAIL/PARTIAL。


### E5 SmartDNS 功能级

- 前置：B 阶段启动完成；相关服务已启用/凭据/配置就绪（用例内特别说明除外）。

- 步骤：
  ```sh
  R 'echo servers=$(uci -q show smartdns | grep -c =server)'
  R 'uci set smartdns.@smartdns[0].enabled=1; uci commit smartdns; /etc/init.d/smartdns restart; sleep 3'
  R 'grep -E "^(bind|server )" /tmp/etc/smartdns/smartdns.conf | head -6'
  R 'ss -lntup | grep -E ":53"'
  R 'nslookup www.baidu.com 127.0.0.1'
  ```
- 精确预期：servers ≥ 2；配置含 `bind [::]:53` 与至少 2 个上游；53 监听；nslookup 返回 A/AAAA（非 SERVFAIL）。
- 判定：SERVFAIL 或 53 未监听 → FAIL；仅上游被墙 → PARTIAL。
- 测试后恢复 `enabled=0`。
- 证据：`E5_smartdns.txt`。
- 失败动作：记录进程/端口/配置/数据面证据；功能层不通过不得用状态层替代，记 FAIL/PARTIAL。


### E6 DDNS 取址（单 WAN + 手动脚本源）

- 前置：下一版固件 `ddns-scripts` 已升级到 2.8.7；默认 `ip_source=network`。
- 步骤：
  ```sh
  R 'apk list --installed | grep "^ddns-scripts"'        # 期望 2.8.7-r2
  R 'uci show ddns | grep -E "ip_source|ip_network"'      # 期望 network + wan/wan6
  R '/etc/ddns/get_v4.sh; /etc/ddns/get_v6.sh'            # IPv4 期望 10.0.2.15；IPv6 可为空
  # 手动脚本源（opt-in，仅验证可用后恢复）
  R 'uci set ddns.myddns_ipv4.enabled=1; \
     uci set ddns.myddns_ipv4.ip_source=script; \
     uci set ddns.myddns_ipv4.ip_script=/etc/ddns/get_v4.sh; \
     uci commit ddns; /etc/init.d/ddns restart; sleep 4'
  R 'logread | grep -i ddns | tail -8'
  R 'uci set ddns.myddns_ipv4.enabled=0; \
     uci delete ddns.myddns_ipv4.ip_script 2>/dev/null; \
     uci set ddns.myddns_ipv4.ip_source=network; \
     uci set ddns.myddns_ipv4.ip_network=wan; \
     uci commit ddns; /etc/init.d/ddns restart'
  ```
- 精确预期：
  - 版本为 `ddns-scripts-2.8.7-r2`；
  - 默认来源是 `network` + `wan`/`wan6`（不改默认）；
  - `get_v4.sh` 输出 `10.0.2.15`，脚本按 `pppoe-wan → wan → eth1` 取址；
  - 切到脚本源后 ddns 服务不崩溃；日志出现 `No or private or invalid IP '10.0.2.15'`（因为默认 `upd_privateip=0` 拒绝私网地址）即证明脚本已被读取；若把 `upd_privateip=1` 临时打开，则应出现 `detected via script` 并尝试更新（provider 为占位符会失败，属预期）；
  - 恢复 `network/wan`、`enabled=0` 后服务正常。
- 判定：版本不符、脚本无输出、切换后服务崩溃 → FAIL。
- 证据：`E6_ddns.txt`。
- 失败动作：记录进程/端口/配置/数据面证据；功能层不通过不得用状态层替代，记 FAIL/PARTIAL。


### E7 DDNSTO / frps / cloudflared

- 前置：B 阶段启动完成；相关服务已启用/凭据/配置就绪（用例内特别说明除外）。

- 步骤：
  ```sh
  R 'ps w | grep -E "ddnsto|frps|cloudflared" | grep -v grep'
  R 'ss -lntp | grep -E ":7000|:<udpxy-port>"'
  ```
- 精确预期：frps running、7000 LISTEN；ddnsto 进程存在（需 token 才能连真实服务）；cloudflared 默认关闭。
- 判定：frps 未监听 → FAIL；真实连接 → SKIP（无凭据）。
- 证据：`E7_tunnels.txt`。
- 失败动作：记录进程/端口/配置/数据面证据；功能层不通过不得用状态层替代，记 FAIL/PARTIAL。


### E8 aria2 真实下载

- 前置：创建下载目录（默认 `/mnt/sda1/aria2` 不存在会启动失败）。
- 步骤：
  ```sh
  R 'mkdir -p /mnt/sda1/aria2; uci set aria2.main.enabled=1; uci commit aria2; /etc/init.d/aria2 restart; sleep 2'
  R 'curl -s http://127.0.0.1:<aria2-rpc-port>/jsonrpc -d "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"aria2.getVersion\"}"'
  # 宿主起 20MB 文件 HTTP 服务（10.0.2.2:28099），guest addUri 下载并校验 MD5
  R 'curl -s http://127.0.0.1:<aria2-rpc-port>/jsonrpc -d "{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"aria2.addUri\",\"params\":[[\"http://10.0.2.2:28099/big.bin\"]]}"'
  R 'sleep 15; ls -lh /mnt/sda1/aria2/big.bin; md5sum /mnt/sda1/aria2/big.bin'
  ```
- 精确预期：RPC 返回 `aria2 1.37.x`；下载文件存在且 MD5 与宿主一致。
- 判定：RPC 失败或 MD5 不符 → FAIL；宿主 HTTP 服务未起 → PARTIAL（环境）。
- 测试后关闭 aria2。
- 证据：`E8_aria2.txt`。
- 失败动作：记录进程/端口/配置/数据面证据；功能层不通过不得用状态层替代，记 FAIL/PARTIAL。


### E9 taskplan 实际执行

- 前置：B 阶段启动完成；相关服务已启用/凭据/配置就绪（用例内特别说明除外）。

- 步骤：
  ```sh
  R 'uci set taskplan.@global[0].enabled=1; uci add taskplan task; \
     uci set taskplan.@task[-1].name="S20P-TEST"; \
     uci set taskplan.@task[-1].time="* * * * *"; \
     uci set taskplan.@task[-1].command="echo taskplan-ok >> /tmp/taskplan-test"; \
     uci commit taskplan; /etc/init.d/taskplan restart; sleep 70'
  R 'cat /tmp/taskplan-test; /etc/init.d/taskplan status'
  ```
- 精确预期：文件至少一行 `taskplan-ok`；`status` 返回正常文案（非 usage）。
- 判定：无输出或 status 仍是 `Syntax:` → FAIL。
- 测试后清理任务并 `enabled=0`。
- 证据：`E9_taskplan.txt`。
- 失败动作：记录进程/端口/配置/数据面证据；功能层不通过不得用状态层替代，记 FAIL/PARTIAL。


### E10 Samba 实际读写（关闭 v1 PARTIAL）

- 前置：eMMC 上建共享目录；preset 增加 445 转发：
  ```text
  # 在 clx-s20p-v102 preset 的 lan-forwards 中追加
  hostfwd=tcp:127.0.0.1:28445-192.168.1.1:445
  ```
  冷启动后生效。
- 步骤：
  ```sh
  R 'mkdir -p /mnt/sda1/testshare; echo hello-s20p > /mnt/sda1/testshare/host.txt; chmod 777 /mnt/sda1/testshare'
  R 'uci add sambashare; uci set sambashare.@sambashare[-1].name="testshare"; \
     uci set sambashare.@sambashare[-1].path="/mnt/sda1/testshare"; \
     uci set sambashare.@sambashare[-1].read_only="no"; \
     uci set sambashare.@sambashare[-1].guest_ok="yes"; \
     uci set sambashare.@sambashare[-1].create_mask="0666"; \
     uci set sambashare.@sambashare[-1].dir_mask="0777"; uci commit sambashare'
  R '/etc/init.d/samba4 restart; sleep 3; testparm -s 2>/dev/null | grep -A3 testshare'
  # 宿主
  smbclient //127.0.0.1/testshare -p 28445 -N -c 'ls; put /etc/hostname guest.txt; get host.txt /tmp/host_from_guest.txt'
  cat /tmp/host_from_guest.txt
  R 'cat /mnt/sda1/testshare/guest.txt'
  ```
- 精确预期：testparm 显示共享路径与 guest ok；宿主 `ls` 看到 `host.txt`；`put` 成功；`get` 内容 `hello-s20p`；guest 侧能看到 `guest.txt`。
- 判定：任一方向读写失败 → FAIL；445 转发无法加入 → PARTIAL（必须写明“仅 testparm 配置层通过，未做真实读写”）。
- 证据：`E10_samba.txt` + `E10_samba.png`。
- 失败动作：记录进程/端口/配置/数据面证据；功能层不通过不得用状态层替代，记 FAIL/PARTIAL。


### E11 UPnP 实际映射（关闭 v1 PARTIAL）

- 前置：B 阶段启动完成；相关服务已启用/凭据/配置就绪（用例内特别说明除外）。

- 步骤：
  ```sh
  R 'uci set upnpd.config.enabled=1; uci commit upnpd; /etc/init.d/miniupnpd restart; sleep 2'
  R 'ss -lntp | grep -E ":5000|:5351"'
  R 'curl -s http://127.0.0.1:5000/rootDesc.xml | head -40'
  # 从 rootDesc.xml 提取 serviceType 与 controlURL（WANIPConnection/WANPPPConnection）
  # 发 SOAP AddPortMapping（guest 本地执行）
  R 'curl -s -X POST "http://127.0.0.1:5000<controlURL>" \
     -H "Content-Type: text/xml" -H "SOAPAction: urn:schemas-upnp-org:service:WANIPConnection:1#AddPortMapping" \
     -d "<s:Envelope ...><NewRemoteHost></NewRemoteHost><NewExternalPort>18080</NewExternalPort>\
        <NewProtocol>TCP</NewProtocol><NewInternalPort><http-port></NewInternalPort>\
        <NewInternalClient>192.168.1.1</NewInternalClient><NewEnabled>1</NewEnabled>\
        <NewPortMappingDescription>S20P-TEST</NewPortMappingDescription><NewLeaseDuration>0</NewLeaseDuration>..."'
  R 'nft list ruleset | grep -i 18080; iptables -t nat -L MINIUPNPD -n 2>/dev/null | grep 18080'
  ```
- 精确预期：rootDesc.xml 返回 200 且含 serviceType/controlURL；AddPortMapping 返回 `HTTP/1.1 200`；nft/iptables 出现 18080 映射；再用 `GetExternalIPAddress` 或 `GetSpecificPortMappingEntry` 确认条目存在。
- 判定：SOAP 失败或无映射规则 → FAIL；仅端口监听无法取 rootDesc → PARTIAL。
- 测试后删除映射并关闭 upnpd。
- 证据：`E11_upnp.txt`。
- 失败动作：记录进程/端口/配置/数据面证据；功能层不通过不得用状态层替代，记 FAIL/PARTIAL。


### E12 通知队列 + mock webhook 实际 POST（新增）

- 前置：宿主启动记录 POST 的 mock：
  ```sh
  python3 - <<'PY' &
  from http.server import BaseHTTPRequestHandler, HTTPServer
  import json
  class H(BaseHTTPRequestHandler):
      def do_POST(self):
          n=int(self.headers.get('Content-Length','0')); body=self.rfile.read(n)
          open('/tmp/opencode/emu_test_v2/notify_posts.log','ab').write(body+b'\n')
          self.send_response(200); self.end_headers(); self.wfile.write(b'ok')
      def log_message(self,*a): pass
  HTTPServer(('0.0.0.0',18080),H).serve_forever()
  PY
  ```
- 步骤：
  ```sh
  R 'printf "WEBHOOK_URL=http://10.0.2.2:18080/hook\nGAP=900\nGAP_CRIT=3600\n" > /etc/notify.conf; chmod 600 /etc/notify.conf'
  R '/usr/bin/notify.sh --test "S20P v2 notify test"'
  R '/usr/bin/notify.sh CRIT test "queue-1"; /usr/bin/notify.sh CRIT test "queue-2"'
  # 停 mock 后触发，验证入队
  R 'printf "WEBHOOK_URL=http://10.0.2.2:18081/hook\n" > /etc/notify.conf'
  R '/usr/bin/notify.sh CRIT test "offline-1"; ls /tmp/logs/notify-queue/ 2>/dev/null | wc -l'
  # 恢复 mock，flush
  R 'printf "WEBHOOK_URL=http://10.0.2.2:18080/hook\n" > /etc/notify.conf; /usr/bin/notify.sh --flush'
  R 'ls /tmp/logs/notify-queue/ 2>/dev/null | wc -l'
  ```
- 精确预期：mock 日志出现至少 1 条 JSON（含 `"text"`）；防抖生效（同 tag 同消息 900 秒内不重复）；mock 停服时消息入队且队列文件存在；恢复后 `--flush` 清空队列且 mock 收到积压消息。
- 判定：mock 无 POST 或队列不清理 → FAIL。
- 测试后清理 `/etc/notify.conf`（恢复空 WEBHOOK_URL）与队列。
- 证据：`E12_notify.log` + `notify_posts.log`。
- 失败动作：记录进程/端口/配置/数据面证据；功能层不通过不得用状态层替代，记 FAIL/PARTIAL。


### E13 reachability 自定义站点 + interval=0（新增）

- 前置：B 阶段启动完成；相关服务已启用/凭据/配置就绪（用例内特别说明除外）。

- 步骤：
  ```sh
  R 'uci get reachability.config.interval; uci show reachability | grep -c "=site$"'
  R 'uci add reachability site; uci set reachability.@site[-1].name="测试站点"; \
     uci set reachability.@site[-1].short="测"; uci set reachability.@site[-1].url="http://10.0.2.2:28099/"; \
     uci commit reachability'
  R 'uci set reachability.config.interval=0; uci commit reachability'
  R '/usr/bin/reachability-check; cat /tmp/reachability.json 2>/dev/null | head -c 600'
  R 'cat /tmp/reachability.* 2>/dev/null | grep -o "测试站点" | head -1'
  ```
- 精确预期：interval 可写 0；自定义站点出现在结果 JSON 中且 `status=ok`/`code=200`（宿主 HTTP 服务可达）；interval=0 时不自动探测（cron/定时器不触发），手动执行仍产出结果。
- 判定：站点未出现或 interval=0 仍自动探测 → FAIL。
- 测试后删除测试站点、恢复 interval=300。
- 证据：`E13_reachability.txt`。
- 失败动作：记录进程/端口/配置/数据面证据；功能层不通过不得用状态层替代，记 FAIL/PARTIAL。


### E14 备份完整性

- 前置：B 阶段启动完成；相关服务已启用/凭据/配置就绪（用例内特别说明除外）。

- 步骤：
  ```sh
  R 'uci set backup.main.enabled=1; uci commit backup; /usr/sbin/router-backup'
  B=$(R 'ls -t /mnt/sda1/router-backup/config-*.tar.gz | head -1')
  R "sha256sum -c '$B.sha256'"
  tar -tzf <(R "cat '$B'") | grep -E 'etc/config/(network|firewall|dhcp)'
  ```
- 精确预期：生成 tar.gz + `.sha256`；checksum OK；包内含 network/firewall/dhcp；meta 含 host/date/arch/board。
- 判定：checksum 失败或必需配置缺失 → FAIL。
- 证据：`E14_backup.txt`。
- 失败动作：记录进程/端口/配置/数据面证据；功能层不通过不得用状态层替代，记 FAIL/PARTIAL。


### E15 恢复安全

- 前置：B 阶段启动完成；相关服务已启用/凭据/配置就绪（用例内特别说明除外）。

- 步骤（guest 内）：
  1. 构造错误 board 的 metadata 包 → `router-restore` → 期望拒绝。
  2. 不带 CSRF token POST 恢复接口 → 期望 403。
  3. 带 token 恢复同一备份 → 期望成功。
- 精确预期：`拒绝 / 403 / 成功`。
- 判定：任一不符 → FAIL。
- 证据：`E15_restore.txt`。

- 失败动作：记录进程/端口/配置/数据面证据；功能层不通过不得用状态层替代，记 FAIL/PARTIAL。

---


## 6. 阶段 F：故障/并发（F1–F6）

### F1 WAN 断链不误判（替代 v1 F1/F2）

- 前置：E 阶段基线通过；设备可 SSH 管理。

- 步骤：
  ```sh
  R 'ifdown wan; sleep 10'
  R 'ip -4 -br addr show br-lan; ss -ltn | grep -E ":22|:<http-port>"'
  L /   # LAN 管理面
  R 'ifup wan; sleep 12; ip route show default'
  ```
- 精确预期：WAN 断开期间 LAN 管理面（22/<http-port>）仍可达；默认路由消失属预期；`ifup` 后默认路由恢复。
- 判定：LAN 管理面中断 → FAIL（需查 netifd/防火墙）。
- 证据：`F1_wan_down.txt`。
- 失败动作：记录中断时长、日志与恢复后状态；无法恢复记 FAIL。


### F2 防火墙重启不中断

- 前置：E 阶段基线通过；设备可 SSH 管理。

- 步骤：
  ```sh
  R 'ping -c 5 10.0.2.2 & /etc/init.d/firewall restart; wait'
  ```
- 精确预期：最多丢 1 包；重启后规则仍在；`flow add=0`。
- 判定：持续中断 → FAIL。
- 证据：`F2_fw_restart.txt`。
- 失败动作：记录中断时长、日志与恢复后状态；无法恢复记 FAIL。


### F3 网络重载不中断

- 前置：E 阶段基线通过；设备可 SSH 管理。

- 步骤：`R '/etc/init.d/network reload; sleep 2; ping -c 5 10.0.2.2'`
- 精确预期：br-lan 仍 192.168.1.1；ping 恢复；无进程崩溃。
- 判定：接口丢失 → FAIL。
- 证据：`F3_net_reload.txt`。
- 失败动作：记录中断时长、日志与恢复后状态；无法恢复记 FAIL。


### F4 并发连接

- 前置：E 阶段基线通过；设备可 SSH 管理。

- 步骤：
  ```sh
  R 'for i in $(seq 1 100); do wget -q -O /dev/null -T 5 http://10.0.2.2:28099/ & done; wait; free -m'
  ```
- 精确预期：无 OOM/panic；内存稳定（可用 > 800 MB）。
- 判定：OOM 或进程被杀 → FAIL。
- 证据：`F4_concurrent.txt`。
- 失败动作：记录中断时长、日志与恢复后状态；无法恢复记 FAIL。


### F5 错误配置（复用 C13，故障场景复核）

- 前置：C13 已执行。
- 步骤：
  ```sh
  # 再次写入非法值，确认不是首次偶发
  R 'uci set firewall.@rule[-1].src_ip="999.1.1.1"; uci commit firewall'
  R 'fw4 check; echo rc=$?'
  R 'nft list ruleset | grep -c 999.1.1.1'
  R 'uci delete firewall.@rule[-1]; uci commit firewall; /etc/init.d/firewall restart'
  ```
- 精确预期：`fw4 check` 输出 `invalid value '999.1.1.1'` 并跳过该规则（rc=0，`Ruleset passes nftables check`）；nft 中无该非法值；删除后防火墙恢复。
- 判定：非法规则进入 nft 或 fw4 check 失败 → FAIL。
- 证据：`F5_invalid_cfg.txt`。
- 失败动作：记录中断时长、日志与恢复后状态；无法恢复记 FAIL。


### F6 恢复安全（复用 E15，故障场景复核）

- 前置：E15 已执行；准备同板备份与一份错误 board 的 metadata 包。
- 步骤：
  ```sh
  # 1) 错误 board 包
  R 'router-restore /tmp/wrong-board.tar.gz; echo rc=$?'
  # 2) 无 CSRF token POST
  curl --noproxy '*' -s -o /dev/null -w '%{http_code}\n' -X POST \
    -H 'Content-Type: application/json' -d '{}' \
    http://127.0.0.1:28080/cgi-bin/luci/admin/system/routerbackup/restore
  # 3) 带 token 恢复同板备份
  SID=...; TOKEN=...
  curl --noproxy '*' -s -o /dev/null -w '%{http_code}\n' -X POST \
    -H "Cookie: sysauth_http=$SID" -H "X-CSRF-Token: $TOKEN" \
    -d '{"file":"<同板备份>"}' \
    http://127.0.0.1:28080/cgi-bin/luci/admin/system/routerbackup/restore
  ```
- 精确预期：错误 board 包被拒绝（非 0 退出且提示 board mismatch）；无 token POST 返回 `403`；带 token 同板恢复成功（返回 200 且配置可读）。
- 判定：错误包被接受、无 token 被放行、或同板恢复失败 → FAIL。
- 证据：`F6_restore_safety.txt`。

- 失败动作：记录中断时长、日志与恢复后状态；无法恢复记 FAIL。

---


## 7. 阶段 G：稳定性与守护（G1–G9）

### G1 igmpproxy-guard 杀进程自恢复（新增）

- 前置：E/H 相关服务已按用例要求运行；允许杀进程/临时改配置并在测后恢复。

- 步骤：
  ```sh
  R '/etc/init.d/igmpproxy-guard status'
  PID=$(R 'pgrep -f "igmpproxy-guard" | head -1')
  R "kill -9 $PID"
  sleep 40
  R '/etc/init.d/igmpproxy-guard status; pgrep -f igmpproxy-guard | head -2'
  R 'logread | grep -i "igmpproxy-guard" | tail -5'
  ```
- 精确预期：初始 running；kill 后 procd 在 5 秒内拉起（respawn 3600 5 0）；40 秒后 running 且 PID 变化；日志有 respawn 记录。
- 判定：未自动恢复 → FAIL。
- 证据：`G1_igmp_guard.txt`。
- 失败动作：记录杀进程前后 PID、日志、恢复时间；模拟器限制导致无法复现记 PARTIAL/SKIP。


### G2 tailscale-route-guard 杀进程自恢复（新增）

- 前置：E/H 相关服务已按用例要求运行；允许杀进程/临时改配置并在测后恢复。

- 步骤：
  ```sh
  R '/etc/init.d/tailscale-route-guard status'
  PID=$(R 'pgrep -f tailscale-route-guard | head -1')
  R "kill -9 $PID"; sleep 15
  R '/etc/init.d/tailscale-route-guard status; pgrep -f tailscale-route-guard | head -2'
  ```
- 精确预期：初始 running；kill 后自动恢复 running；若 tailscaled 未运行，守护仍应存活（不应退出）。
- 判定：未恢复或守护随 tailscaled 退出 → FAIL。
- 证据：`G2_ts_guard.txt`。
- 失败动作：记录杀进程前后 PID、日志、恢复时间；模拟器限制导致无法复现记 PARTIAL/SKIP。


### G3 通知队列上限与清理（新增）

- 前置：E/H 相关服务已按用例要求运行；允许杀进程/临时改配置并在测后恢复。

- 步骤：
  ```sh
  # 指向不可达 webhook，连续触发 60 条不同消息
  R 'printf "WEBHOOK_URL=http://10.0.2.2:18082/hook\n" > /etc/notify.conf'
  R 'i=1; while [ $i -le 60 ]; do /usr/bin/notify.sh INFO q "msg-$i"; i=$((i+1)); done'
  R 'ls /tmp/logs/notify-queue/*.msg 2>/dev/null | wc -l'
  ```
- 精确预期：队列文件数 ≤ QUEUE_MAX（50），不无限增长；旧文件按时间被清理；日志记录失败原因。
- 判定：队列 > 50 或目录异常膨胀 → FAIL。
- 测试后清空队列并恢复 `/etc/notify.conf`。
- 证据：`G3_queue.txt`。
- 失败动作：记录杀进程前后 PID、日志、恢复时间；模拟器限制导致无法复现记 PARTIAL/SKIP。


### G4 safereboot cron 存活（新增）

- 前置：E/H 相关服务已按用例要求运行；允许杀进程/临时改配置并在测后恢复。

- 步骤：
  ```sh
  R 'grep safereboot /etc/crontabs/root'
  R '/etc/init.d/autoreboot start; sleep 2; grep -c "safereboot-daily" /etc/crontabs/root'
  # 冷启动后复查
  R 'grep "safereboot-daily" /etc/crontabs/root'
  ```
- 精确预期：行存在且标签为 `#safereboot-daily`；autoreboot 启动后不删除；冷启动后仍在。
- 判定：行被删除 → FAIL。
- 注意：**不执行 safereboot.sh 本体**（会重启挂死 QEMU）。
- 证据：`G4_safereboot.txt`。
- 失败动作：记录杀进程前后 PID、日志、恢复时间；模拟器限制导致无法复现记 PARTIAL/SKIP。


### G5 iptv-private /opt/share/iptv 迁移（新增）

- 前置：E/H 相关服务已按用例要求运行；允许杀进程/临时改配置并在测后恢复。

- 步骤：
  ```sh
  R '/etc/init.d/iptv-private status; ls -la /opt/share/iptv/ 2>/dev/null'
  R 'readlink -f /root/iptv.template.m3u; readlink -f /etc/channel_pool.json'
  R 'curl -s http://127.0.0.1/iptv/iptv.m3u | head -5'
  ```
- 精确预期：status=`enabled`；`/opt/share/iptv` 存在且权限 700；旧路径为指向新路径的软链（若文件存在）；M3U 为动态脚本且不报 template missing（模板缺失时输出 `#ERROR: template missing`，模拟器无私有模板属预期，需注明）。
- 判定：迁移未执行或软链指向错误 → FAIL；模板缺失 → PARTIAL（私有数据不入固件，设计）。
- 证据：`G5_iptv.txt`。
- 失败动作：记录杀进程前后 PID、日志、恢复时间；模拟器限制导致无法复现记 PARTIAL/SKIP。


### G6 USB 速率模式切换（新增，功能级）

- 前置：E/H 相关服务已按用例要求运行；允许杀进程/临时改配置并在测后恢复。

- 步骤：
  ```sh
  R '/usr/bin/usb-mode status'
  R '/usr/bin/usb-mode apply usb2; sleep 3; /usr/bin/usb-mode status'
  R 'P=$(ls /sys/bus/usb/devices/usb2/*/usb2-port*/disable | head -1); cat $P'
  R '/usr/bin/usb-mode apply usb3; sleep 3; /usr/bin/usb-mode status'
  R 'cat $P'
  ```
- 精确预期：usb3→`port_disable=0`、`speed=5000Mbps`；usb2→`port_disable=1`、speed=unknown/480；切回 usb3→`port_disable=0`、`speed=5000`；切换过程中 aria2/Samba 正常停止/重启、`/mnt/sd` 正确卸载/重挂（若挂载）。
- 判定：port_disable 不变化或切回后设备不枚举 → FAIL。
- 证据：`G6_usb_toggle.txt`。
- 失败动作：记录杀进程前后 PID、日志、恢复时间；模拟器限制导致无法复现记 PARTIAL/SKIP。


### G7 单 WAN 反向断言（新增）

- 前置：E/H 相关服务已按用例要求运行；允许杀进程/临时改配置并在测后恢复。

- 步骤：
  ```sh
  R 'apk list --installed 2>/dev/null | grep -i mwan3; opkg list-installed 2>/dev/null | grep -i mwan3'
  R 'ls /etc/config/mwan3 /etc/init.d/mwan3 2>/dev/null'
  R 'ip rule; ip route show table 1 2>/dev/null; ip route show table 2 2>/dev/null'
  R 'uci show network | grep -c wanb'
  ```
- 精确预期：无 mwan3 包/配置/服务；`ip rule` 无 mwan3 规则；无 wanb 接口；表 1/2/3 无默认路由。
- 判定：任一存在 → FAIL。
- 证据：`G7_singlewan.txt`。
- 失败动作：记录杀进程前后 PID、日志、恢复时间；模拟器限制导致无法复现记 PARTIAL/SKIP。


### G8 10 分钟 NAT 探测

- 前置：E/H 相关服务已按用例要求运行；允许杀进程/临时改配置并在测后恢复。

- 步骤：
  ```sh
  for i in $(seq 1 20); do
    R 'wget -q -O /dev/null -T 3 http://10.0.2.2:28099/ && echo ok || echo FAIL'
    sleep 30
  done | tee /tmp/opencode/emu_test_v2/G8_nat.txt
  ```
- 精确预期：20/20 `ok`（宿主 HTTP 服务需常驻；若无，用 `ping 10.0.2.2` 替代并注明）。
- 判定：任一 FAIL → FAIL（区分宿主服务停止 vs 固件）。
- 证据：`G8_nat.txt`。
- 失败动作：记录杀进程前后 PID、日志、恢复时间；模拟器限制导致无法复现记 PARTIAL/SKIP。


### G9 PID/内存稳定与致命日志

- 前置：E/H 相关服务已按用例要求运行；允许杀进程/临时改配置并在测后恢复。

- 步骤：
  ```sh
  # 每 2 分钟采样 5 次
  R 'ps -eo pid,comm | sort > /tmp/ps1; free -m'
  # ... 5 次后 diff
  R 'dmesg | grep -iE "panic|oom|segfault"'
  R 'logread | grep -iE "panic|segfault|oom|killed process"'
  tail -200 $(ls -t /tmp/opencode/router-emulator/logs/console_*.log | head -1) | tr '\r' '\n' | grep -iE 'panic|oops|segfault'
  ```
- 精确预期：核心进程 PID 不变（除已测 kill 恢复项）；可用内存不持续下降；三条日志检查全空。
- 判定：异常重启/内存泄漏/致命日志 → FAIL。
- 证据：`G9_stability.txt`。

- 失败动作：记录杀进程前后 PID、日志、恢复时间；模拟器限制导致无法复现记 PARTIAL/SKIP。

---


## 8. 阶段 H：内部实现（H1–H12）

### H1 FullCone NAT1 的 nft 实现

- 前置：B 阶段启动完成；相关服务/二进制/配置可读。

- 步骤：
  ```sh
  R 'nft list table inet fw4 | grep -i fullcone'
  R 'lsmod | grep -i fullcone'
  R 'cat /proc/net/nf_conntrack | grep -i udp | head -2'
  ```
- 精确预期：两条语句：
  ```
  meta nfproto ipv4 meta l4proto { tcp, udp, 132, 136 } fullcone comment "!fw4: wan IPv4 fullcone NAT dstnat"
  meta nfproto ipv4 meta l4proto { tcp, udp, 132, 136 } fullcone to :1024-65535 comment "!fw4: wan IPv4 fullcone NAT srcnat"
  ```
  无独立 fullcone 模块（由内核 nft 语句提供）；UDP conntrack 含双向 tuple。
- 判定：无 `fullcone` 语句 → FAIL。
- 证据：`H1_fullcone.txt`。
- 失败动作：记录命令输出与源码/脚本行号；与预期不符记 FAIL 并给出定位。


### H2 OpenClash 控制器 API

- 前置：B 阶段启动完成；相关服务/二进制/配置可读。

- 步骤：
  ```sh
  SECRET=$(R 'grep -E "^secret:" /etc/openclash/config.yaml | head -1 | cut -d: -f2-' | tr -d ' \r"')
  curl --noproxy '*' -s -H "Authorization: Bearer $SECRET" http://127.0.0.1:29090/version
  curl --noproxy '*' -s -H "Authorization: Bearer $SECRET" http://127.0.0.1:29090/proxies \
    | python3 -c 'import json,sys;print(list(json.load(sys.stdin)["proxies"]))'
  curl --noproxy '*' -s -H "Authorization: Bearer $SECRET" http://127.0.0.1:29090/rules \
    | python3 -c 'import json,sys;print(len(json.load(sys.stdin)["rules"]))'
  ```
- 精确预期：`{"meta":true,"version":"v1.19.x"}`；proxies 含 DIRECT/REJECT/PROXY 等；rules ≥1。
- 判定：401 或无内核版本 → FAIL（需先按 OpenClash 要求放置 `config/<name>.yaml` 并启用）。
- 证据：`H2_openclash_api.txt`。
- 失败动作：记录命令输出与源码/脚本行号；与预期不符记 FAIL 并给出定位。


### H3 Docker 配置源

- 前置：B 阶段启动完成；相关服务/二进制/配置可读。

- 步骤：
  ```sh
  R 'tr "\0" " " < /proc/$(pidof dockerd)/cmdline'
  R 'cat /tmp/dockerd/daemon.json'
  R 'uci show dockerd | grep -E "data_root|storage_driver|http_proxy"'
  R 'nft list ruleset | grep -E "docker0|MASQUERADE|ICC" | head -10'
  ```
- 精确预期：`--config-file=/tmp/dockerd/daemon.json`；`data-root=/opt/docker`；ICC 与 MASQUERADE 链存在；docker0 172.17.0.1/16。
- 结论固化：`/etc/docker/daemon.json` 不生效，必须改 UCI `dockerd.globals.*`。
- 判定：配置源不符 → FAIL。
- 证据：`H3_docker_internals.txt`。
- 失败动作：记录命令输出与源码/脚本行号；与预期不符记 FAIL 并给出定位。


### H4 备份脚本逻辑

- 前置：B 阶段启动完成；相关服务/二进制/配置可读。

- 步骤：
  ```sh
  R 'grep -nE "sysupgrade -l|exclude|required|sha256|board|arch|unsafe" /usr/sbin/router-backup /usr/sbin/router-restore | head -30'
  B=$(R 'ls -t /mnt/sda1/router-backup/config-*.tar.gz | head -1')
  R "tar -tzf '$B' | grep -E 'etc/config/(network|firewall|dhcp)' | head -5"
  R "sha256sum -c '$B.sha256'"
  ```
- 精确预期：清单与 sysupgrade 一致；排除列表保护必需配置；checksum/board/arch 校验逻辑存在；tar 含必需配置。
- 判定：缺任一保护 → FAIL。
- 证据：`H4_backup_internals.txt`。
- 失败动作：记录命令输出与源码/脚本行号；与预期不符记 FAIL 并给出定位。


### H5 iStore socket + ttyd 二进制

- 前置：B 阶段启动完成；相关服务/二进制/配置可读。

- 步骤：
  ```sh
  R 'grep -nE "nixio.socket|http.sock|ISTOREOS_PORT|connect failed" /usr/lib/lua/luci/controller/istore_backend.lua | head -10'
  R 'strings /usr/bin/ttyd | grep -c uv_run'
  R 'ls -l /var/run/quickstart/http.sock'
  ```
- 精确预期：先 Unix socket 后 TCP；`uv_run` ≥1；socket 存在。
- 判定：仅 TCP 或 uv_run=0 → FAIL。
- 证据：`H5_backend_ttyd.txt`。
- 失败动作：记录命令输出与源码/脚本行号；与预期不符记 FAIL 并给出定位。


### H6 SmartDNS/DNS 链路

- 前置：B 阶段启动完成；相关服务/二进制/配置可读。

- 步骤：见 E5；补充：
  ```sh
  R 'uci show dhcp.@dnsmasq[0] | grep -E "port|server"'
  R 'ss -lntup | grep <clash-dns-port>'
  ```
- 精确预期：三者之一可用（dnsmasq:53 / OpenClash:<clash-dns-port> / smartdns:53）；无 LAN DNS 黑洞。
- 判定：三者皆失败 → FAIL。
- 证据：`H6_dns_chain.txt`。
- 失败动作：记录命令输出与源码/脚本行号；与预期不符记 FAIL 并给出定位。


### H7 QuickStart 停用/恢复网络（新增，LAN_CONTROL §2/§6）

- 前置：B 阶段启动完成；相关服务/二进制/配置可读。

> 模拟器无真实客户端 MAC，按 device_restriction_store 语义做等价构造，并在台账注明“等价性”。

- 步骤：
  ```sh
  # 停用：写 firewall 规则 + 生成 nft 快路径（等价 QuickStart 行为）
  R 'uci add firewall rule; uci set firewall.@rule[-1].name="BL_TEST"; \
     uci set firewall.@rule[-1].src="lan"; uci set firewall.@rule[-1].dest="wan"; \
     uci set firewall.@rule[-1].target="REJECT"; uci set firewall.@rule[-1].proto="all"; \
     uci set firewall.@rule[-1].src_mac="02:11:22:33:44:55"; \
     uci set firewall.@rule[-1].quickstart_access_version="1"; uci commit firewall'
  R 'printf "iifname \"br-lan\" ether saddr 02:11:22:33:44:55 jump reject_to_wan comment \"QuickStart pause TEST\"\n" > /etc/config/quickstart-access.nft'
  R 'fw4 check && echo fw4_ok; /etc/init.d/firewall restart'
  R 'nft list chain inet fw4 forward | grep -i "QuickStart pause"'
  # 恢复
  R 'uci delete firewall.@rule[-1]; uci commit firewall; : > /etc/config/quickstart-access.nft; /etc/init.d/firewall restart'
  R 'nft list chain inet fw4 forward | grep -ci "QuickStart pause"'
  R 'uci show firewall | grep -c quickstart_block'
  ```
- 精确预期：停用后 nft forward 链出现 `QuickStart pause TEST` 规则且 `fw4_ok`；恢复后计数 `0`、UCI 无残留。
- 判定：规则不出现或恢复后残留 → FAIL。
- 证据：`H7_quickstart_pause.txt`。
- 失败动作：记录命令输出与源码/脚本行号；与预期不符记 FAIL 并给出定位。


### H8 quickstart-netpolicy 启用 + tc（新增）

- 前置：B 阶段启动完成；相关服务/二进制/配置可读。

- 步骤：
  ```sh
  R 'test -x /usr/bin/quickstart-netpolicy && echo bin_ok; ls /etc/init.d/quickstart-netpolicy'
  R 'uci set quickstart-netpolicy.main.enabled=1; uci commit quickstart-netpolicy; /etc/init.d/quickstart-netpolicy restart; sleep 3'
  R '/etc/init.d/quickstart-netpolicy status; ss -lntp | grep 8765'
  R 'curl -s http://127.0.0.1:8765/api/v1/system/health'
  R 'tc filter show dev br-lan ingress | head -20'
  ```
- 精确预期：二进制/init 存在；启用后服务 running、8765 监听；health 返回 `healthy`；`tc filter show` 有 eBPF/filter 条目（内核支持时）。
- 判定：health 失败 → FAIL；tc 无条目但 health 正常 → PARTIAL（注明 eBPF 内核限制），不得升级为 PASS。
- 测试后 `enabled=0` 并停止。
- 证据：`H8_netpolicy.txt`。
- 失败动作：记录命令输出与源码/脚本行号；与预期不符记 FAIL 并给出定位。


### H9 nlbwmon 实际数据（新增，关闭 v1 PARTIAL）

- 前置：B 阶段启动完成；相关服务/二进制/配置可读。

- 步骤：
  ```sh
  R 'ls -la /opt/share/nlbwmon/ 2>/dev/null'
  # 产生流量：guest 多次下载宿主 20MB 文件
  R 'for i in 1 2 3; do wget -q -O /dev/null http://10.0.2.2:28099/big.bin; done'
  R 'sleep 20; /usr/libexec/nlbwmon-action periods'
  P=$(R '/usr/libexec/nlbwmon-action periods' | grep -oE '[0-9]{4}-[0-9]{2}-[0-9]{2}/[0-9]+' | head -1)
  R "/usr/libexec/nlbwmon-action download -t '$P' | head -c 800"
  R 'ls -lh /opt/share/nlbwmon/'
  ```
- 精确预期：periods 返回非空周期；download 输出含主机/字节数；DB 文件在 `/opt/share/nlbwmon` 且大小增长。
- 判定：periods 空或 DB 不生成 → FAIL；流量未产生（宿主服务缺失）→ PARTIAL。
- 证据：`H9_nlbwmon.txt`。
- 失败动作：记录命令输出与源码/脚本行号；与预期不符记 FAIL 并给出定位。


### H10 首启默认保障

- 前置：B 阶段启动完成；相关服务/二进制/配置可读。

- 步骤：
  ```sh
  R 'ls /etc/uci-defaults/'
  R 'grep -n "flow_offloading" /etc/uci-defaults/93-firewall-offload-off 2>/dev/null || echo "已执行并移除（预期）"'
  R 'grep -nE "pppoe-wan|wan" /etc/ddns/get_v4.sh | head -3'
  ```
- 精确预期：uci-defaults 已执行移除；DDNS 脚本优先 `pppoe-wan`（真机）且单 WAN 下顺序合理。
- 判定：脚本仍存在或顺序取错 → FAIL。
- 证据：`H10_boot_defaults.txt`。
- 失败动作：记录命令输出与源码/脚本行号；与预期不符记 FAIL 并给出定位。


### H11 USB 模式实现内部

- 前置：B 阶段启动完成；相关服务/二进制/配置可读。

- 步骤：
  ```sh
  R 'P=$(ls /sys/bus/usb/devices/usb2/*/usb2-port*/disable | head -1); echo "$P"; cat "$P"'
  R 'ls /sys/bus/platform/drivers/xhci-mtk/ | head'
  R 'grep -nE "PORT_GLOB|XHCI_DEV|unmount|aria2|samba" /usr/bin/usb-mode | head -20'
  ```
- 精确预期：`usb2-port*/disable` 可写；xhci-mtk 驱动目录存在；脚本含卸载/停服务/重挂逻辑；状态字段与 sysfs 一致。
- 判定：无可控端口节点 → FAIL（模拟器差异需注明）；有节点但脚本未使用 → FAIL。
- 证据：`H11_usb_internals.txt`。
- 失败动作：记录命令输出与源码/脚本行号；与预期不符记 FAIL 并给出定位。


### H12 通知队列实现内部

- 前置：B 阶段启动完成；相关服务/二进制/配置可读。

- 步骤：
  ```sh
  R 'grep -nE "WEBHOOK_URL|GAP|QUEUE_MAX|QUEUE_DIR|notify.log|--test|--flush" /usr/bin/notify.sh | head -25'
  R 'ls -ld /mnt/sd/logs /opt/logs /tmp/logs 2>/dev/null'
  R 'stat -c "%a %n" /etc/notify.conf 2>/dev/null'
  ```
- 精确预期：三级目录回退顺序（/mnt/sd/logs → /opt/logs → /tmp/logs）；QUEUE_MAX=50；`--test` 绕过防抖；`--flush` 逐条重试并在成功后删除；配置文件 600。
- 判定：实现与文档不符 → FAIL。
- 证据：`H12_notify_internals.txt`。

- 失败动作：记录命令输出与源码/脚本行号；与预期不符记 FAIL 并给出定位。

---


## 9. 最终判定清单

```
[ ] A1-A5  产物/SHA256/格式/manifest（无 mwan3）/补丁锚点(uv_run)/rootfs 无旧文件
[ ] B1-B10 冷启动/内核/默认态(offload=0/0 fullcone=1 flow=0 ttyd=0 renderer=dom usb3)
           /uci-defaults/cron/单 WAN/服务总表/双守护 running
[ ] C1-C14 LuCI 登录/系统/接口/防火墙/DHCP/诊断/iStore四标签/备份/固件磁贴
           /双卡片/USB页/通知页/错误输入/Tailscale
[ ] D1-D7  冷启动持久化/network reload/offload 用 firewall restart/备份文件
           /uci-default 不重复/USB 模式持久/cron 持久
[ ] E1-E15 SSH/ttyd 真终端/Docker/OpenClash/SmartDNS/DDNS/frps/aria2/taskplan
           /Samba 实际读写/UPnP 实际映射/通知 mock POST/reachability 自定义+interval=0
           /备份完整性/恢复安全
[ ] F1-F6  WAN 断链 LAN 管理面/防火墙重启/网络重载/100 并发/错误配置/恢复安全
[ ] G1-G9  双守护杀进程自恢复/通知队列上限/safereboot 存活/IPTV 迁移/USB 切换
           /单 WAN 反向断言/10 分钟 NAT/PID 内存与致命日志
[ ] H1-H12 fullcone nft/OpenClash API/Docker 配置源/备份脚本/iStore socket+ttyd
           /DNS 链路/QuickStart 停用恢复/netpolicy+tc/nlbwmon 数据/首启保障
           /USB 内部/通知内部
```

通过标准：

1. A–H 全部 PASS，真机项标注 SKIP 并说明原因，方可给出“可刷真机”的前置结论。
2. **功能级用例（E2/E10/E11/E12/E13、H7/H8/H9）必须真数据面 PASS 方可称“功能层通过”**；PARTIAL 逐条写明限制，汇总时禁止升级。
3. 任何 FAIL 必须先定位到文件/服务/规则层，修复后重跑对应用例与冒烟 47 项。

---

## 10. 真机阶段（本轮不执行）

1. 刷前备份：`sgdisk -b`、factory 分区、MAC/Wi-Fi 校准、`/etc/config`、`/opt/docker`、`/mnt/sd`（已有 `/mnt/sd/s20p-backup-20261207`，刷前需刷新）。
2. 准备原厂固件与回滚介质；确认 sysupgrade 不破坏 p6 `/opt`。
3. 设 root 密码后再启用 ttyd/OpenClash 管理入口（安全要求）。
4. 刷后验证：WAN/LAN 单线、Wi-Fi 射频、WED/HNAT、IPv6/IPTV 组播、USB3 物理速率、FullCone 多公网源、Tailscale 登录、Docker overlay2。
5. 验证 `igmpproxy-guard`、`tailscale-route-guard` 真机重启后自动 running。
6. 验证 QuickStart 停用网络对真实客户端 MAC 生效、quickstart-netpolicy eBPF 真实限速。

---

## 11. 已知限制与残余风险（诚实清单）

### 11.1 模拟器限制（必须标注，不得当作 PASS）

| # | 限制 | 影响用例 |
|---|---|---|
| 1 | guest `reboot`/`safereboot.sh` 会挂死 QEMU | D1/D7/G4 改用冷启动 |
| 2 | 无真实 Wi-Fi 射频/WED/HNAT | B4 仅内核层；真机 SKIP |
| 3 | 无真实组播源 | igmpproxy/udpxy 仅进程层（G1） |
| 4 | 无 USB3 物理链路/供电差异 | G6/B9/H11 仅模式逻辑 |
| 5 | slirp 单源 IP | FullCone 多源、吞吐 SKIP |
| 6 | 无 Tailscale/DDNS/cloudflared 凭据 | C14/E6/E7 部分 PARTIAL |
| 7 | 默认无 445 转发 | E10 需改 preset 冷启动，否则 PARTIAL |
| 8 | eBPF/tc 内核支持不确定 | H8 可能 PARTIAL |
| 9 | 无真实客户端 MAC | H7 为等价构造，台账注明 |
| 10 | 时间漂移导致 TLS 证书校验失败 | Tailscale 日志噪声，非固件问题 |

### 11.2 模拟器根本无法覆盖（必须真机）

1. Wi-Fi 射频发射、WED、MT7986 校准数据。
2. MTK PPE/HNAT 硬件加速。
3. FullCone 端点无关映射（需两个公网源）。
4. IPv6 PD/前缀委派/公网可达。
5. IPTV 真实组播流。
6. 真机 eMMC 115 GB / p6 `/opt` 分区与 sysupgrade 写分区行为。
7. Tailscale 登录、OpenClash 真实订阅、cloudflared Tunnel、ddnsto 真实连接。
8. Docker overlay2/fuse-overlayfs（模拟器可能用 vfs）。
9. 真机刷写与回滚（GPT/factory/原厂固件）。
10. USB3 物理速率与供电稳定性。

### 11.3 构建/交付残余风险

- 上游已 pin `2800922`，可复现性较 v1 提升；仍依赖 feed 快照。
- 本地构建产物未经云 Actions 复现（本轮）。
- 真机回滚介质尚未准备。

---

## 12. 证据与输出

- 截图：`/tmp/opencode/emu_test_v2/*.png`
- 命令输出：`/tmp/opencode/emu_test_v2/*.txt`
- 日志差分：`/tmp/opencode/logs/v2/<ID>_*.txt`
- 结果台账：`/tmp/opencode/s20p-wrt_release/docs/TEST_EXECUTION_V2.md`
- 冒烟脚本：`/tmp/opencode/s20p-emulator-check.sh`（47 项，必须 PASS=47 FAIL=0）
- 仓库验证文档：`docs/VALIDATION.md`、`docs/EMULATOR_TEST.md`
- 历史基线：`/home/HOST_USER/TEST_REPORT.md`、`/home/HOST_USER/FINAL_REPORT.md`
