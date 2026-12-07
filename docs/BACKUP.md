# 定时备份配置说明（S20P）

更新时间：2026-12-07
实现：`/usr/sbin/router-backup`（v2）+ LuCI `系统 → 定时备份`

## 1. 可配置项

| UCI 字段 | 含义 | 默认 |
|---|---|---|
| `enabled` | 启用定时备份 | `0` |
| `target` | 目标挂载点，如 `/mnt/sd` | 空（自动选第一个 `/mnt/*`） |
| `subdir` | 备份子目录 | `router-backup` |
| `keep` | 保留份数（1–100） | `10` |
| `freq` | `daily` / `weekly` / `monthly` / `custom` | `daily` |
| `hour` / `minute` | 执行时间 | `4` / `0` |
| `weekday` | 每周几（0=周日） | `0` |
| `day` | 每月几号（1–28） | `1` |
| `cron` | 自定义 5 段 cron（仅 `freq=custom`） | 空 |
| `include_config` | 系统配置（sysupgrade 清单） | `1` |
| `include_docker` | Docker 卷/配置（排除镜像层） | `0` |
| `include_opt` | `/opt`（自动排除 Docker 目录） | `0` |
| `include_iptv` | `/opt/share/iptv` | `0` |
| `include_paths` | 额外绝对路径，空格分隔 | 空 |
| `exclude` | 排除列表（可多条） | 内置 OpenClash/SmartDNS 数据 |

## 2. 时间与 safereboot 的关系

- 默认备份 **04:00**，safereboot 在 **03:12**，两者错开；
- 备份运行时会在 `/var/run/router-backup.lock` 加锁；
- `safereboot.sh` 启动时若发现备份锁，最多等待 10 分钟；仍占用则**放弃本次重启**，避免卸载 U 盘导致备份损坏。

## 3. 内容选择

- **系统配置**：等同于 `sysupgrade -l`，包含 `/etc/config/*`、`/etc/ddns`、`/etc/notify.conf` 等；恢复时最有用。
- **Docker**：只包含 `/opt/docker` 下的卷和配置，排除 `overlay2`、`image`、`containers`、`tmp`、`network`、`plugins`；镜像层不会备份。
- **/opt**：整个 `/opt`；若同时勾选 Docker，Docker 目录由 Docker 规则处理（不会重复排除）。
- **IPTV**：`/opt/share/iptv`（模板/池子，含 token，注意保管）。
- **自定义路径**：每行一个绝对路径，不支持通配符和空格。

## 4. 位置、保留与空间

- 备份文件：`<target>/<subdir>/config-<host>-<时间>.tar.gz`；
- 同时生成 `packages-*.txt`、`meta-*.txt`、`.sha256`；
- 保留 `keep` 份，超出按时间删除旧文件及其附属文件；
- 备份前要求目标盘至少 **1GB 空闲**，不足直接失败，不会写半个包；
- 目标盘必须是挂载点；`target` 留空时自动选第一个已挂载的 `/mnt/*`。

## 5. 调度

保存 LuCI 或执行以下命令后，会重写 `/etc/crontabs/root`：

```sh
/usr/sbin/router-backup schedule
```

- 会删除旧版无标签的 `0 3 * * * /usr/sbin/router-backup`，以及本脚本自己的 `# router-backup` 行；
- `enabled=0` 时只删除，不添加；
- 自定义 cron 只允许数字、`*`、`,`、`/`、`-`，必须是 5 段。

## 6. 恢复的限制（重要）

- LuCI 的“恢复”使用 `router-restore`，只恢复 **系统配置**（`sysupgrade -r`）；
- 如果备份包含 `/opt/docker`、`/opt` 或自定义路径，**不能**用一键恢复还原这些数据；
- 需要时手动解包：

```sh
tar -tzf /mnt/sd/router-backup/config-xxx.tar.gz | grep '^opt/'
tar -xzf /mnt/sd/router-backup/config-xxx.tar.gz -C / opt
```

- 恢复前先停 Docker/Samba/aria2，避免文件被占用；
- 跨设备型号/架构的配置恢复会被 `router-restore` 拒绝，这是保护，不是故障。

## 7. 验证

```sh
/usr/sbin/router-backup status
/usr/sbin/router-backup --dry-run
/usr/sbin/router-backup
ls -lh /mnt/sd/router-backup/
sha256sum -c /mnt/sd/router-backup/config-*.tar.gz.sha256
```

## 8. 注意

- 备份包含 `/etc/config/ddns`、`/etc/notify.conf`、Tailscale state 等敏感信息，U 盘请妥善保管；
- 备份运行时会 `sync`，但不停止 Samba/aria2/Docker；数据库类文件可能不是一致性快照；
- 若启用了 `include_docker`，备份体积可能很大，注意 U 盘空间和备份时长。
