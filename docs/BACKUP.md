# 定时备份配置说明（S20P）

更新时间：2026-12-08
实现：`/usr/sbin/router-backup`（v3）+ `/usr/sbin/router-restore` + LuCI `系统 → 定时备份`
默认模板：`/etc/config/backup`（含注释说明，首次刷机即可参考）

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
- 备份、恢复、USB 模式切换和安全重启共用 `/var/run/router-maintenance.lock`；
- `safereboot.sh` 启动时若发现维护锁，最多等待 10 分钟；仍占用则**放弃本次重启**，避免卸载 U 盘或覆盖数据导致损坏。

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
- 备份前按内容分级预检目标盘可用空间：纯配置 ≥256MB、含 IPTV/自定义路径 ≥512MB、含 Docker/`/opt` ≥1GB；不足直接失败，不会写半个包；
- 目标盘必须是挂载点；`target` 留空时自动选第一个已挂载的 `/mnt/*`。

## 5. 调度

保存 LuCI 或执行以下命令后，会重写 `/etc/crontabs/root`：

```sh
/usr/sbin/router-backup schedule
```

- 会删除旧版无标签的 `0 3 * * * /usr/sbin/router-backup`，以及本脚本自己的 `# router-backup` 行；
- `enabled=0` 时只删除，不添加；
- 自定义 cron 只允许数字、`*`、`,`、`/`、`-`，必须是 5 段。

## 6. 恢复（自动解包，无需手工）

备份归档内写入 `/s20p-backup.manifest`，记录 `MODE` 和 `DATA_PATHS`；恢复脚本据此自动判断并解包数据。

LuCI“已有备份”里勾选 **同时恢复数据（/opt、Docker 卷等）** 即可。未勾选时只恢复系统配置，mixed 归档中的数据成员会被过滤，不会误解包 `/opt`、Docker 或 IPTV 数据。恢复任务串行执行，页面会显示真实状态和日志；失败时不会假报“即将重启”。命令行：

```sh
# 只校验（校验和、路径安全、数据清单）
/usr/sbin/router-restore --check /mnt/sd/router-backup/config-xxx.tar.gz

# 仅系统配置（旧行为）
/usr/sbin/router-restore /mnt/sd/router-backup/config-xxx.tar.gz

# 系统配置 + 数据（/opt、Docker 卷、IPTV、自定义路径）
/usr/sbin/router-restore --full /mnt/sd/router-backup/config-xxx.tar.gz

# 配置 + 数据 + 补装缺失软件（需联网）
/usr/sbin/router-restore --full --packages /mnt/sd/router-backup/config-xxx.tar.gz

# 只恢复数据，不动系统配置，也不重启（服务会自动拉起）
/usr/sbin/router-restore --data /mnt/sd/router-backup/config-xxx.tar.gz
```

执行顺序与保护：

1. 校验 `.sha256`、归档路径（拒绝绝对路径和 `..`）、设备型号，并预估数据解包后的空间；
2. 配置恢复前自动生成 `/tmp/pre-restore-*.tar.gz`；
3. 数据恢复前停止 `dockerd`、`samba4`、`aria2`、`nlbwmon`，避免写入中的文件被覆盖；
4. 只解包清单中的 `DATA_PATHS`，数据归档里的 `etc/`、`usr/`、`lib/` 等系统路径会被拒绝；
5. `--data` 完成后 `sync`、拉起服务并结束（不重启）；`--full`/默认配置恢复完成后 `sync` 并重启（5 秒倒计时）。

注意：

- 数据恢复是**覆盖式**：备份中有的文件会还原，备份后新增的文件不会删除；需要“完全一致”时请先清理对应目录；
- Docker 镜像层本来就不在备份内，恢复后首次启动容器可能需要重新拉取镜像；
- 跨设备型号/架构的恢复会被拒绝，这是保护，不是故障；
- 旧版（v1.1.0 之前）备份没有 manifest，`--full` 会自动退化为“只恢复系统配置”。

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
