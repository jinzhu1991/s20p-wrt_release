# 自定义脚本、Cron 与触发器（scriptmgr）

更新时间：2026-12-09

## 目标

参考 Padavan/老毛子的自定义脚本思路，提供一套不依赖 `/tmp` 的持久化脚本管理：

- 重启、sysupgrade 后脚本和配置不丢
- Cron 由 UCI 配置生成，不靠手工编辑 `/etc/crontabs/root`
- 支持事件触发器：开机、WAN/LAN 上下线、USB 插拔、按键、手动
- 每次运行有独立日志、退出码、超时和并发保护
- LuCI 页面：**服务 → 脚本与触发器**

## 存储与持久化

| 内容 | 路径 |
|---|---|
| 脚本元数据/内容 | `/etc/config/scriptmgr`（UCI） |
| 生成的脚本 | `/etc/scripts/<name>.sh` |
| 运行日志 | `/etc/scripts/logs/<name>.log` |
| 生成/清理 Cron | `/etc/crontabs/root`，行尾标记 `# scriptmgr:<name>` |
| 运行锁 | `/var/lock/scriptmgr/<name>.lock` |

`/etc/config/scriptmgr` 和 `/etc/scripts` 已加入 `sysupgrade.conf`。  
脚本内容以 UCI 为准；不要直接改 `/etc/scripts/<name>.sh`，下次 reload 会被覆盖。

## 页面字段

- 启用
- 名称：字母、数字、下划线、短横线，不能重复
- Cron 表达式：5 段，留空表示不定时
- 触发器：开机 / WAN 上线 / WAN 下线 / LAN 上线 / LAN 下线 / USB 插入 / USB 拔出 / 按键 / 手动
- 超时秒数：默认 300
- 脚本内容：建议 `#!/bin/sh` 开头
- 操作：立即运行、查看日志

## 运行机制

- `/etc/init.d/scriptmgr`（START=99）
  - 启动时从 UCI 重新生成 `/etc/scripts/*.sh` 和 Cron
  - 延迟 10 秒触发一次 `boot`
  - 停止时清掉自己的 Cron 行
- `/usr/bin/scriptmgr run <name> <trigger> [args...]`
  - `flock` 防重入
  - `timeout` 限制运行时间
  - 日志超过 512KB 轮转为 `.log.1`
  - 同时写 `logger -t scriptmgr`
- `/usr/bin/scriptmgr trigger <event> [iface]`
  - 遍历 UCI 中启用的脚本，匹配 triggers 后后台执行
- Hotplug
  - `iface`：`wan-up` / `wan-down` / `lan-up` / `lan-down`
  - `block`：`usb-add` / `usb-remove`
  - `button`：`button`（如果设备有按键事件）

## Padavan / 老毛子对照

Padavan 的做法：

- 脚本放在 `/etc/storage`，重启和升级不丢
- 提供启动后、WAN 上下线、WPS 按键、VPN、USB 打印机等执行点
- Cron 在 Web 里编辑，日志走 syslog

本实现的对应关系：

| Padavan | scriptmgr |
|---|---|
| `/etc/storage/started_script.sh` | `boot` 触发器 |
| WAN 上/下活动脚本 | `wan-up` / `wan-down` |
| USB 热插拔脚本 | `usb-add` / `usb-remove` |
| WPS/按键脚本 | `button` |
| 自定义 Crontab | Cron 表达式字段，自动生成 |
| syslog 日志 | 每脚本独立日志 + `logger` |

比 Padavan 原版更稳的地方：Cron 不靠重启后手工 re-add，配置和脚本内容都在 UCI；每次运行有独立日志、超时和锁。

## 已验证（2026-12-09 真机）

- 创建测试脚本 `test`
- 手动触发：`/usr/bin/scriptmgr run test manual`，日志正常
- WAN 触发：`/usr/bin/scriptmgr trigger wan-up wan`，日志正常
- 开机触发：`/etc/init.d/scriptmgr restart` 后 10 秒执行 `boot`，日志正常
- Cron：`*/20 * * * * /usr/bin/scriptmgr run test cron # scriptmgr:test` 已生成
- LuCI：页面加载、保存、立即运行、查看日志均正常
- 测试后已删除测试脚本和日志，当前为空配置

## 注意

- 页面修改后点 **保存**；保存会提交 UCI 并立即 reload 脚本/Cron。
- 脚本以 root 运行，等同于给路由器 root shell 权限，只放可信内容。
- `taskplan` 仍保留用于预设系统任务（重启、重启网络等）；自定义脚本/触发器用 **服务 → 脚本与触发器**。
- 如果同一台设备既用 cron 又用事件触发器，注意避免重复执行；脚本内部的 `flock` 只防同一脚本并发，不防不同脚本重复。
