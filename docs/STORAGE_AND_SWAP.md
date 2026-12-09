# 存储、交换与 OpenClash 数据目录（2026-12-09）

## zram-swap

- 已加入 `S20P-WIFI-YES.config`：`CONFIG_PACKAGE_zram-swap=y`。
- 2 GB 内存默认约 1 GB 压缩交换（`MemTotal/2048`），使用 `lzo`，只在内存压力时占用实际 RAM。
- 可在 `系统 → 系统 → zram` 或 `/etc/config/system` 的 `zram_size_mb`、`zram_comp_algo` 调整。
- 状态：`/etc/init.d/zram status`、`/etc/init.d/zram compact`。

## OpenClash Geo 数据

### 改为按需更新

`97-openclash-geo-manual` 会关闭以下自动更新并删除 `#openclash-cron-task` 行：

- `geo_auto_update` / `geosite_auto_update` / `geoip_auto_update` / `geoasn_auto_update`
- `chnr_auto_update`

手动更新（LuCI OpenClash 设置页也有按钮）：

```sh
/usr/share/openclash/openclash_geo.sh geoip
/usr/share/openclash/openclash_geo.sh geosite
/usr/share/openclash/openclash_geo.sh geoasn
/usr/share/openclash/openclash_geo.sh ipdb
/usr/share/openclash/openclash_chnroute.sh
```

### 可设置数据目录

OpenClash 把 Geo/ASN/规则数据写死在 `/etc/openclash`。`/usr/bin/openclash-data`
通过符号链接把可重新下载的数据放到其他已挂载目录：

```sh
/usr/bin/openclash-data status
/usr/bin/openclash-data set /mnt/sd/openclash-data
/usr/bin/openclash-data apply
/usr/bin/openclash-data revert
```

- `set` 要求目标目录已挂载；`/mnt/sd` 是 USB SSD 时必须开机已挂载。
- 迁移的数据：`GeoIP.dat`、`GeoSite.dat`、`ASN.mmdb`、`Country.mmdb`、
  `china_ip_route.ipset`、`china_ip6_route.ipset`、`rule_provider/`。
- 配置保存在 `/etc/config/openclash_data`（sysupgrade 会保留）。
- `block` hotplug 在 USB 挂载后自动执行 `apply`；U 盘不在时保留现有文件。
- 目标盘丢失时 OpenClash 可能缺少 Geo 数据，请确保 USB 常驻或执行 `revert`。

## AxonHub

- 已从构建配置和 custom_feed 同步列表移除（`luci-app-axonhub`、`axonhub`）。
- 其他可选应用（Lucky、Cloudflared、EasyTier）保留，默认仍禁用。
