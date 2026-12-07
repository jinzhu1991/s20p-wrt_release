# S20P 上游选择分析（2026-12-07）

## 结论

**现在不建议切到官方 OpenWrt / ImmortalWrt LTS 或 stable 主线。**

原因不是“官方不够稳”，而是**官方树里没有 S20P 设备支持**：

- 官方 `openwrt/openwrt` master 的 `target/linux/mediatek/filogic/base-files/etc/board.d/02_network` 没有 `s20p`
- 官方 `immortalwrt/immortalwrt` master 同样没有 `s20p`
- 官方 DTS 树里也没有 `s20p` / `supergateway` 设备

S20P 的支持在社区下游：

| 项目 | 分支/基线 | 内核 | S20P 支持 | 特点 |
| --- | --- | --- | --- | --- |
| `VIKINGYFY/immortalwrt` | `owrt`（自用多平台） | 6.18.60 | `supergateway,s20p` | 当前在用；PPE 全量；跟进快，非 release 分支 |
| `chasey-dev/immortalwrt-mt798x-rebase` | `25.12` | 6.12 | `clx,s20p` | ImmortalWrt 25.12 + MTK feeds，更接近稳定分支 |
| `LucxXxifer/clx-s20p-firmware` | 基于 chasey-dev 25.12 | 6.12 | `clx,s20p` | S20P 专项；固定上游 `9f39797...`；有 U-Boot GPT 修复和发布流程 |
| `yhlh9982/Actions-OpenWrt-MT798X` | 多个 MT798x 分支 | 6.12/6.6 | `clx s20p` | 使用 MTK 闭源 WiFi，和当前开源 WiFi 路线不同 |
| `ben-29/Actions-OpenWrt-lgs2007m` | hanwckf 系 | 6.6 | `CLX-S20P` | 闭源 WiFi，另一条生态 |

OpenWrt 官方版本现状：

- **25.12.x 是当前 stable**，内核 6.12.71，官方设备表没有 S20P
- **24.10 已在 2026-09 后进入 EOL/有限维护**，不适合作为新基线
- 因此“切到 OpenWrt LTS”对 S20P 实际不可行，除非自己把设备 DTS/网络/交换/无线全部移植过去

## 为什么现在问题多

当前基线是 `VIKINGYFY/immortalwrt@owrt`：

- 多平台自用分支，不是 S20P 专项 release
- 每天可能前进，内核 6.18，功能和驱动都较新
- 我们的 S20P 定制、QuickStart、iStore、nlbwmon、IPTV、Docker 等都叠在它上面
- 上游一动，设备/驱动/包版本就可能变，出现“刷好后又修”的循环

这不是某一个包的问题，而是**追踪 HEAD + 多层定制**的必然结果。

## 建议的稳定路线

### 第一步：先冻结，不换树

给当前 `owrt` 设定一个**已验证的上游 commit**，只在这一个 commit 上发稳定版；要升级时单独开分支，跑完整验收后再合并。

当前运行版本是 `r0-2800922`，可先以它作为 known-good 基线。注意：仓库里的 `COMMIT_HASH` 目前只参与缓存指纹，`pre_clone_action.sh` 并不会 checkout 指定 commit；如果启用 pin，需要同时补上 checkout 逻辑，否则会出现“构建了 HEAD、标记成旧 commit”的危险情况。

### 第二步：减少同时运行的引擎

- 设备停网：QuickStart firewall + nft（已确定，不依赖 netpolicy）
- 限速/配额：`quickstart-netpolicy`（按需启用）
- 历史流量：nlbwmon（已迁 `/opt`）
- 不再引入 Bandix、EQoS 主路径、taskplan 停网
- 详见 `docs/LAN_CONTROL.md`

### 第三步：如果要做 v2 大版本，再评估迁移

优先评估 `chasey-dev/immortalwrt-mt798x-rebase@25.12`，参考 `LucxXxifer/clx-s20p-firmware` 的固定版本和 U-Boot GPT 修复。

但这是一次**换基座**，不是 sysupgrade 小升级：

- 设备名从 `supergateway,s20p` 变成 `clx,s20p`
- DTS、交换、WiFi、eMMC、风扇/LED、U-Boot 环境都可能不同
- 需要完整备份、U-Boot 救援路径、逐项硬件验收
- 不应在当前机器上直接原地试

## 推荐决策

```text
短期：不换上游；pin 当前 commit，冻结功能，做稳定版
中期：继续用 VIKINGYFY owrt，但只接受经过验收的 commit
长期：如果 S20P 专项 25.12 基线成熟，再单独开分支迁移
```

“换官方 LTS”不是当前可选方案；官方没有 S20P 支持。真正能减少返工的是**固定上游 + 固定包版本 + 验收清单**，而不是频繁换树。
