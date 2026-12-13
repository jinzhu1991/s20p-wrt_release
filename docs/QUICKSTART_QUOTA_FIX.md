# QuickStart 配额删除失败修复（v0.18.0-s20p3）

## 现象

在 LuCI 的 QuickStart 设备管理中删除流量配额（或访问限制）后，设备仍被
断网，重启 quickstart 后封禁规则被重新写回，必须手动清状态才能恢复。
界面删除操作看起来成功，实际未落到 nft 层。

## 根因（上游代码）

删除配额走 `SetQuota(enabled=false)`，先调 `releaseQuotaAccess` 恢复访问，
再删 `traffic-insights.json` 中的记录。但在真正删除之前，
`stageQuotaAccessBindings` 会调用 `bindDeviceAccessRules` 逐条检查
防火墙中**所有设备**的历史 `quickstart_block` 规则：只要任意一条旧规则
的作用域（逻辑网络/区域）按不出或不一致，就返回 `PolicyError`，
整批事务回滚——无关设备的孤儿旧规则把目标设备的配额删除一起连坐了。
状态文件里的配额记录因此永远删不掉，serve 每次启动又照记录把
`reject_to_wan` 规则重新写回 `/etc/config/quickstart-access.nft`。

A/B 实证（同一设备、同一条作用域故意不符的测试旧规则、
同样的配额设置/删除序列）：

- 原版 0.18.0：删除返回“原上网规则的区域与主局域网不一致”，记录未变（回滚）
- 补丁版：删除成功，`quotas` 与 `quotaRuntime` 全部清空

## 修复（两层加固）

补丁文件：`wrt_core/quickstart-patches/0001-access-binding-orphan-skip.patch`
（基于上游 tag `v0.18.0`）。

1. `bindDeviceAccessRules` 目标感知：旧规则解析失败时，只跳过并原样保留
   **非目标设备**的孤儿规则（不重分配给任何网络），不再毒化整批；
   操作对象**自身**的旧规则仍按原逻辑报错，直到其归属被证实。
   删除配额/恢复访问等调用方通过 context 显式声明目标 MAC
   （`withAccessBindingTargets`）；后台每 30 秒的对账不设目标，
   孤儿规则被跳过并在下一个周期重试，不再持续刷错误。
2. `stageQuotaAccessBindings` 降级：绑定迁移失败只记录在案，
   不阻断配额事务本身（迁移仍由后台对账重试）。

新增回归测试 `TestLegacyOrphanForOtherDeviceDoesNotBlockTargetWrite`：
孤儿属于别的设备时目标写入成功，属于目标设备自身时仍报错；
原有 `TestMultiLANLegacyAccessNarrowedToOriginalNetwork` 等用例保持通过。

## 两条封禁链路（修复后均实测通过）

| | 直接断网（联网权限开关） | 配额断网（超额自动封禁） |
|---|---|---|
| 入口 | `device-restrictions/apply`（kind=access） | `traffic-quota`（action=block，后台对账触发） |
| 落盘 | UCI `quickstart_block_<mac>` 规则 + `quickstart-access.nft` 即时拦截 | 同左，规则额外带 `quickstart_owner=quota`，状态文件记 `blocked/restoreAccess` |
| 解除 | 再次 apply 开通 | 删除配额 → 按记录恢复原访问状态并清记录 |

## 固化方式

补丁版二进制直接进固件 overlay：
`wrt_core/files/S20P-WIFI-YES/usr/sbin/quickstart`（覆盖包内二进制），
`build.sh` 在打包前校验其 SHA256
（`9241d9dfe4cf1b1ae06bb6017beeee2978dc27f3a62c7ffa7b6f48de53918499`）。
`99-quickstart-maintain` 在每次开机/升级时幂等恢复两服务自启并去重
防火墙 include（只保留后端管理的命名段 `quickstart_access_prepend`）。

二进制来源：上游 `istoreos/quickstart` tag `v0.18.0` 源码打上述补丁后
交叉编译（`CGO_ENABLED=0 GOOS=linux GOARCH=arm64`，核心
`./backend/cmd/backend`），`version` 仍报告 0.18.0，核对请看 SHA256。

## 回滚

删除仓库 overlay 中的 `usr/sbin/quickstart` 即可回到包内原版；
设备上原版备份位于 `/root/quickstart.bak20261212-orig`（如保留）。

## 上游

补丁同时向上游提交 PR（fork 分支）。在上游发布修复版本后，
可删除 overlay 中的二进制，回归包内版本并跑一遍两条链路回归。
