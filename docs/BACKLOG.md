# 构建待办 / 需求记录

记录尚未进入固件、但已确认要在后续构建中实现的需求。

---

## B-001 USB 2.0 / 3.0 速率切换管理（下次固件编译实现）

- **登记日期**：2026-12-04
- **优先级**：中
- **来源**：真机 USB 存储反复掉线排查

### 背景 / 现状（2026-12-04 实测）

```
USB 控制器   usb@11200000（xhci-mtk）
当前速率     USB 3.0 SuperSpeed 5000 Mbps（根 hub 20000）
外接设备     SD Card Reader（读卡器 + 58.4G SD 卡）
掉线         dmesg "device offline error" 94 次并持续增长
日志特征     USB disconnect → new SuperSpeed USB device（反复）
```

判断：读卡器在 USB3 下供电/接触不稳导致掉线。需要给用户一个**可切换 USB 2.0 / 3.0** 的管理入口，降速以提升稳定性。

### 需求

1. LuCI 增加“USB 速率模式”选项：`自动 / 强制 USB 2.0 / 强制 USB 3.0`。
2. 配置持久化（UCI），重启后保持。
3. 切换后无需重刷固件，重载/重启 USB 控制器即可生效。
4. 默认保持 `自动`（不改变现有行为）。

### 实现方案（建议）

- **首选：DTS + 运行时脚本组合**
  - DTS 给 `usb@11200000` 增加 `maximum-speed` 可选项，或保留默认并在启动脚本中通过 sysfs 控制。
  - 新增 UCI 配置，例如：
    ```
    config usb 'usb'
        option mode 'auto'   # auto | usb2 | usb3
    ```
  - 新增 `/etc/init.d/usb-speed`（或 hotplug 脚本）：
    - `usb2`：禁用 USB3 根 hub（`echo 0 > /sys/bus/usb/devices/usb2/authorized` 或 unbind/rebind `xhci-mtk`），使设备回落到 USB2 480Mbps。
    - `usb3`：恢复默认。
    - `auto`：不干预。
  - LuCI：在“系统 → 系统”或新增“系统 → USB”页，提供三选一 + 说明。
- **备选：构建期选项**
  - 若运行时切换不稳定，则在 DTS 中固定 `maximum-speed = "high-speed"`（强制 2.0）作为一个独立构建变体。

### 验收标准

1. 三种模式可在 LuCI 切换并持久化。
2. 切换为 `usb2` 后，`/sys/bus/usb/devices/2-1/speed` 为 `480`（或设备枚举到 USB2 总线），存储可正常挂载读写。
3. 切换为 `usb3` 后恢复 `5000`。
4. 连续 1 小时无 `device offline error` 增长（在 usb2 模式下）。
5. `auto` 模式不改变现有行为。

### 风险 / 注意

- 运行时禁用 USB3 根 hub 不一定能让设备回落到 USB2（取决于设备与端口实现），需真机验证。
- 禁用 USB3 会影响同一控制器上的其他 USB3 设备。
- SD 读卡器掉线的根因也可能是供电/线材/接触，软件降速只是缓解；文档中应同时建议更换带供电 HUB 或 USB2 线。

---

## B-002 恢复 IPTV Xtream 服务（待源码）

- **登记日期**：2026-12-04
- **状态**：缺 `/usr/bin/iptv-xtream.py` 源码；旧备份、p6、宿主机镜像均未找到。
- **需求**：恢复 8080 的 Xtream Codes 兼容 API（player_api.php / get.php / xmltv.php），供 InkonabTV / IPTV Smarters 使用。
- **下一步**：向用户索取原始脚本，或按文档描述重写并做客户端兼容测试。

## B-003 恢复 IPTV 热插拔与路由修复脚本（待源码）

- 缺 `/usr/bin/ts-route-fix`、`/etc/hotplug.d/iface/99-iptv`、`/etc/hotplug.d/iface/99-ts-route`。
- 当前由 `iptvguard.sh`（每 2 分钟）兜底 IPTV；Tailscale 正常，暂不影响。
- 下次构建可考虑把这些逻辑并入 iptvguard 或重新实现。

---

## B-004 mwan3 双拨启动可靠性（v1.0.1 已修，下次构建生效）

- **登记日期**：2026-12-04
- **背景**：v1.0.1 上启用 mwan3 3.6.12 时报 `unknown and tracking is down (31)`，表 1/3 为空；`mwan3rtmon` 日志 `cannot open nft batch file`，服务停在 inactive。
- **根因**：mwan3 的 `restart`（stop+start）存在竞态，`mwan3rtmon` 在 `table inet mwan3`/`mwan3_custom_v4` 尚未建立时启动并退出，导致整个服务 inactive。mwan3 代码与旧 APK 完全一致，内核加路由/nft skeleton 本身都正常。
- **已验证**：手动 `nft -f /lib/mwan3/mwan3-skeleton.nft` 后 `mwan3 start` → wan/wanb 双 online、表 1/3 有默认路由、141 条 nft 链；随后启动 OpenClash，7890 正常、两套 ip rule 并存，**可共存**。
- **修复（已进仓库）**：
  - `wrt_core/files/S20P-WIFI-YES/etc/init.d/mwan3-pre`（START=98）：mwan3 启动前预加载 nft skeleton。
  - `etc/uci-defaults/89-mwan3-pre-enable`：开机启用该 pre 服务。
  - `target_fixes.sh`：给 mwan3 init 追加幂等 `restart()`（stop → 重载 skeleton → start）。
- **验收**：重启后 `mwan3 status` 双 online、表 1/3 有默认路由、OpenClash 7890 正常。
- **真机 A 已应用并验证（2026-12-04）**：安装 mwan3-pre、追加 restart 补丁、启用 mwan3；重启后 `wan/wanb online`、`table1/3 default=1`、`nft=141`、`balanced wan 50%/wanb 50%`、OpenClash 7890、baidu 200、DNS 正常。
- **新风险 B-005**：OpenClash 的 `ip rule 900 to 100.64.0.0/10 lookup 52` 与 Tailscale（也用 100.64/10）冲突；table 52 被重建为空/异常时，回给 Tailscale 对端的包会被丢，表现为 `tailscale ping` 通但 TCP 22/80 超时。正常重启本次未复现，但需在 OpenClash 重启后校验 table 52。
