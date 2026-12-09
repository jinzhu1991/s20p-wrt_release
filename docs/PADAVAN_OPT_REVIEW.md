# Padavan / opt.cn2qq.com 脚本仓库审阅

更新时间：2026-12-09  
来源：`https://opt.cn2qq.com/`

## 先纠正一个名字

这个站是 **Padavan（老毛子）** 的固件和扩展仓库，不是 PandoraBox（潘多拉）。  
两者不是一个系统：

- Padavan：Asuswrt 分支，脚本大量依赖 `nvram`、`/etc/storage`、`mtd_storage.sh`
- PandoraBox：OpenWrt 分支，半开源，核心代码不完整公开

所以这里的脚本可以学架构和交互，**不能直接搬到 S20P/OpenWrt**。

## 站点结构

| 路径 | 内容 |
|---|---|
| `padavan/` | 各型号 Padavan `.trx` 固件 + `MD5.txt`，约 1.4 GiB |
| `opt-script/` | 扩展脚本目录，约 335 KiB |
| `opt-file/` | 扩展脚本依赖的二进制、库、Web UI、字典、证书，约 836 MiB |
| `旧文件/` | 历史版本 |
| `默认配置.txt` | Padavan 默认网关/账号/密码 + 一键更新命令 |
| `0.txt` | emoji 列表，无关 |

我完整解包了 `opt-script.tgz`，并查看了 `opt-file/` 索引。  
`padavan/*.trx` 是 u-boot uImage + LZMA 内核；已解到内核层，rootfs 不是普通 squashfs，暂未继续深拆，因为扩展脚本仓库更有参考价值。

## opt-script 架构

```text
opt-script/
├── script/
│   ├── init.sh                 # 公共环境、PATH、日志、状态/重启辅助函数
│   ├── Sh01_mountopt.sh        # /opt 挂载与升级
│   ├── Sh10_clash.sh           # Clash
│   ├── Sh18_v2ray.sh           # V2Ray
│   ├── Sh32_frp.sh             # frp
│   ├── Sh89_tailscale.sh       # Tailscale
│   ├── Sh90_ddns_to.sh         # DDNSTO
│   ├── Sh91_AdGuard_Home.sh    # AdGuardHome
│   ├── ...                     # 约 80 个模块
│   ├── sh_ezscript.sh          # 按钮/快捷脚本
│   └── sh_opt_script_check.sh  # 周期自检/更新
├── www_sh/                     # Web CGI 动作包装脚本
├── scriptsh.txt                # 脚本 MD5 清单
├── www_shsh.txt                # Web UI MD5 清单
├── app_ver_n.txt               # NVRAM 版本标记
├── up.sh                       # 固件一键更新
├── go.sh                       # V2Ray 官方安装器
└── mtd_storage.sh              # /etc/storage 持久化到 MTD
```

### 模块脚本的通用模式

每个 `ShNN_*.sh` 基本都是：

1. `source /etc/storage/script/init.sh`
2. 从 `nvram get` 读取配置（`app_82`、`frp_enable` 等）
3. 定义 `*_restart`、`*_get_status`、`*_check`、`*_start`、`*_close`
4. 用 `i_app_restart` / `i_app_get_status` 做“配置指纹变化才重启”
5. 用 `logger -t "【模块名】"` 写日志
6. 用 `iptables`、`cru`（cron）、`wgetcurl.sh` 完成实际动作
7. 末尾 `case "$ACTION" in start|stop)` 供 Web/命令行调用

### Web UI 的模式

`www_sh/*` 是薄 CGI：

- 接收 `start/stop/del/菜单参数`
- 写 `nvram` 开关
- 下载/更新对应 `ShNN_*.sh` 和 ASP 页面
- 把 ASP 页面 `mount --bind` 到 `/www/Advanced_Extensions_*.asp`
- 调用模块脚本

`www_shsh.txt`、`scriptsh.txt` 用 MD5 做版本比对；`app_ver_n.txt` 把版本写进 NVRAM。

### 持久化

`mtd_storage.sh` 把 `/etc/storage` 打包成 bz2，写入名为 `Storage` 的 MTD 分区：

- `save` / `load` / `backup` / `restore` / `erase` / `reset` / `fill`
- 启动时解包，关机/修改后保存
- 典型容量 720896 字节

这是 Padavan 专属机制；OpenWrt 不需要，直接用 `/etc` overlay + sysupgrade 备份。

### 自动更新

`up.sh` 的流程很完整：

- `/tmp/up_Firmware` 锁，防止并发
- 读取当前固件版本、目标版本
- 下载 `MD5.txt`，按型号匹配固件
- 下载 `.trx`，MD5 校验
- `mtd_write` 写入 `Firmware_Stub`
- 轮询 `mtd_write` 输出，成功后重启
- 全程 `logger` 记录

思路可以借鉴，但**只校验 MD5、没有签名**，不能照搬到我们的固件。

## 值得借鉴的点

1. **模块清单 + 版本标记**
   - `scriptsh.txt` / `www_shsh.txt` / `app_ver_n.txt`
   - 可以给我们的 `scriptmgr` 增加“脚本模板库/版本号/更新检查”，但校验要用 SHA256 + 签名。

2. **配置指纹才重启**
   - `i_app_restart` / `i_app_get_status` 比较配置 hash，只在变化时重启服务。
   - 我们的 `scriptmgr` 可以给每个脚本记录配置 hash，避免无意义重启。

3. **Web 动作与脚本分离**
   - `www_sh` 只做参数/开关/下载，实际逻辑在 `ShNN`。
   - 我们的 LuCI 页面也可以把“保存/运行/日志/启停”分开，后端统一走 `scriptmgr`。

4. **周期自检**
   - `sh_opt_script_check.sh` 检查 `crond`、`dnsmasq`、服务状态，异常时重启。
   - 可以给 S20P 增加一个“服务自检”脚本：检查 Tailscale/frps/ttyd/OpenClash/WOL/scriptmgr，异常写日志并按需重启。

5. **模块化分类**
   - 代理、隧道、DNS、存储、媒体、通知、Web、打印等分类清晰。
   - 我们的“脚本与触发器”可以增加模板分类，而不是只给一个空白脚本框。

6. **日志统一**
   - 模块用统一 tag 写 syslog，同时保留自己的日志。
   - 我们的 `scriptmgr` 已经是“每脚本日志 + logger”，方向一致。

## 不建议照搬的点

- **大量 `nvram`**：OpenWrt 用 UCI，直接搬会全部失效。
- **`mtd_storage.sh`**：S20P 是 eMMC/overlay，不是 Padavan 的 MTD Storage。
- **`opt-file` 二进制**：多为 MIPS/ARM 旧架构，和 S20P 的 aarch64 不匹配，且许可证/来源复杂。
- **MD5-only 更新**：没有签名，不适合我们的固件更新。
- **root CGI**：Padavan 的 `www_sh` 直接 root 执行，攻击面大；我们的 LuCI 页面必须保持登录/权限控制。
- **直接复制脚本**：大量 `iptables`、`nvram`、`cru`、`/etc/storage` 假设，复制过来只会制造兼容性问题。

## 对 scriptmgr 的下一步建议

优先级从高到低：

1. **脚本模板库**：内置几个安全模板（备份、网络检测、WOL、通知、服务自检），用户一键创建。
2. **运行状态面板**：最后运行时间、退出码、下次 cron 时间、是否正在运行。
3. **配置指纹**：脚本配置变化才重启相关服务，参考 `i_app_restart`。
4. **服务自检模板**：定时检查 Tailscale/frps/ttyd/OpenClash/WOL/scriptmgr，异常 logger + 可选重启。
5. **导入/导出**：脚本包导出为 tar.gz，带 SHA256；导入前校验，不执行未确认内容。

这些是“学架构”，不是“搬代码”。
