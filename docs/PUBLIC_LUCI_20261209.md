# 公网 LuCI：HTTPS + Basic Auth + fail2ban（2026-12-09）

## 目标

- 公网只开 **<https-luci-port>/tcp**，LuCI 必须 HTTPS + Basic Auth + fail2ban。
- LAN/Tailscale 访问保持原样；SSH 不对公网开放。
- 双域名双保险：
  - `<ddns-primary>`：Let's Encrypt，自动续期。
  - `<ddns-backup>`：自签证书（家宽 <http-port>/<https-port> 被封，3322 只支持 A 记录，拿不到公共证书）。

## 最终架构

```text
Internet
  └─ <https-luci-port>/TCP nginx
       ├─ SNI <ddns-primary> → Let's Encrypt RSA
       │    (YR2 ← Root YR ← ISRG Root X1)
       ├─ SNI <ddns-backup> → 自签证书
       │    (CN/SAN=<ddns-backup>, 2036 到期, 不发 HSTS)
       ├─ Basic Auth (<basic-auth-user>)
       ├─ fail2ban：401 / LuCI 403 → nftables drop <https-luci-port>
       └─ proxy → 127.0.0.1:<http-port> uhttpd/LuCI
```

- `uhttpd` 继续只监听 <http-port>，WAN 不放 <http-port>/<https-port>。
- 默认服务器（IP/Tailscale 名访问）用 LAN 自签证书（SAN 含 `192.168.100.1` 与本机名，`luci-lan-cert` 生成），<ddns-provider-b> 专属服务器保留 LE 证书；LAN/Tailscale/loopback 来源由 nginx `geo` 跳过 Basic Auth（公网仍强制），LuCI 登录不受影响。LAN IP 首次访问需点一次“继续访问”接受自签证书，之后 FastNet 同源 iframe 不再重复登录。
- 公网防火墙只有 <https-luci-port>/tcp；22/<ttyd-port>/<clash-port>/<frps-dashboard-port> 均不公网。
- DDNSTO 仍在运行，是另一条入口，不受本方案 Basic Auth/fail2ban 保护；如要求“唯一公网入口”，需单独停用 DDNSTO。

## 域名与证书

### <ddns-provider-b>（干净 HTTPS / 自动续期）

- 域名：`<ddns-primary>`
- 校验：DNS-01，复用 `/etc/config/ddns` 里的 <ddns-provider-b> token。
- 证书：Let's Encrypt，当前 **RSA 2048**，链 `YR2 ← Root YR ← ISRG Root X1`。
- 续期：
  - cron：`0 0 * * * /etc/init.d/acme renew`
  - ACME hotplug：`/etc/hotplug.d/acme/10-nginx`，在 `issued` / `renewed` 后更新 `/etc/nginx/luci-public.crt` 并 reload nginx。
  - 兜底 cron：`10 0 * * * /usr/bin/luci-public-cert && /etc/init.d/nginx reload`。
- 为什么用 RSA：2026 年 Let's Encrypt 默认 EC 证书走新的 Generation Y 根（`YE2 ← Root YE`），部分 Firefox 不信任；RSA 走 `YR2 ← Root YR ← ISRG Root X1`，X1 是 Firefox 早已信任的老根，兼容性更好。
- 当前证书：`notAfter=2027-03-09`，`Le_NextRenewTime=2027-02-07`。

### <ddns-provider-a>（国内主入口 / 自签）

- 域名：`<ddns-backup>`
- 3322 面板只有 A 记录、泛域名、MX；没有 CNAME/TXT/AAAA。
- 家宽 <http-port>/<https-port> 均被封，HTTP-01 和 TLS-ALPN-01 都超时，无法签公共证书。
- 证书：自签 RSA 2048，`CN/SAN=<ddns-backup>`，10 年（到 2036-12-06）。
- **不发 HSTS**：否则浏览器记住 HSTS 后无法再点击“继续访问”跳过自签警告。
- 浏览器首次访问需要“高级 → 继续访问”；之后输入 Basic Auth 和 LuCI 登录。

## Basic Auth

- 用户名：`<basic-auth-user>`
- 密码：24 位随机强密码，保存在设备 `/root/luci-public-password.txt`（600）；本次已在对话中交付。
- 重置：`luci-public-passwd`，会生成新密码并写回 `/root/luci-public-password.txt`。
- htpasswd：`/etc/nginx/luci.htpasswd`（600）。

## fail2ban

- 版本 1.1.0，nftables 独立表 `inet f2b-table`，只 drop <https-luci-port>。
- Jails：
  - `nginx-http-auth`：`/var/log/nginx/luci-error.log` 的 Basic Auth 失败。
  - `nginx-luci`：`/var/log/nginx/luci-access.log` 的 `POST /cgi-bin/luci` 403。
  - `nginx-http-401`：未携带或错误的 Basic Auth 导致的 401，防止无认证请求刷日志。
- 参数：`maxretry=5`、`findtime=10m`、`bantime=1h`，递增到 1w；`ignoreip` 含 `127.0.0.1`、`192.168.100.0/24`、`100.64.0.0/10`。
- 日志每 15 分钟检查一次，超过 1 MB 时保留末尾 512 KB，并 reload nginx/fail2ban。
- 防火墙的 `/etc/firewall.fail2ban` include 已禁用：避免开机 S19 早于 nginx S<http-port> 启动 fail2ban，导致日志文件不存在；`inet f2b-table` 在 fw4 reload 后仍保留，不需要该 include。
- 测试：`fail2ban-regex` 对 <ddns-provider-a> 的 401 行、LuCI 403 行均匹配；两个 jail 均为 active。

## FastNet 外网测速（HTTPS 嵌入）

- 背景：FastNet 自带 Web UI 在 `<fastnet-backend-port>/HTTP`；LuCI 在 `<https-luci-port>/HTTPS`，浏览器禁止 HTTPS 页面嵌入 HTTP iframe，首页卡片只能新窗口打开。
- 最终方案：**不新增端口**。nginx 在现有 <https-luci-port> 上增加同源路径：
  - `/webui/`、`/api/`、`/ping`、`/upload` → `proxy_pass http://127.0.0.1:<fastnet-backend-port>`
  - `/apps/fastnet/` → 兼容 LinkEase 元数据入口
  - FastNet 改为 `127.0.0.1:<fastnet-backend-port>`，<fastnet-backend-port> 不对 LAN/WAN 开放
  - iframe URL 为 `https://host:<https-luci-port>/webui/`，与 LuCI 同源，不再弹新窗口、不再触发 mixed content
- 访问控制：FastNet 路径只允许 loopback、`192.168.100.0/24`、Tailscale `100.64.0.0/10` 和 ULA `fc00::/7`；公网仍可登录 <https-luci-port> LuCI，但 FastNet 返回 403。
- 认证：FastNet 路径继承 <https-luci-port> 的 Basic Auth；nginx 转发时移除 `Authorization`，避免把 Basic Auth 密码交给 FastNet。
- 传输：关闭 proxy buffering/cache，支持 SSE 和上传；隐藏上游 `X-Frame-Options`，保留同源 `X-Frame-Options: SAMEORIGIN`。
- 卡片修复：
  - `luci-app-fastnet` 控制器 `action_embed` 返回 `https://host:<https-luci-port>/webui/`。
  - QuickStart 卡片 `chunk.1932f6b1.js` 接受 HTTPS URL，不再标记 mixedContent。
  - 卡片/chunk 加 `?v=fastnet-<https-luci-port>` 查询，避免浏览器缓存旧版本（含已废弃的 8444 版本）。
  - CBI “Open Web UI” 链接走 `embed?proto=...`。
- 预装：FastNet 0.8.10 二进制构建时从 KoolCenter 下载并 SHA256 校验；LuCI/Card/init/config/<https-luci-port> location 进 overlay；`99-fastnet` 首次启动强制 loopback 并 enable/restart。
- 验证：Tailscale 源 `100.99.99.2` 访问 `/webui/`、`/api/nat` 均 200；公网源访问 LuCI 200、`/webui/` 403；8444/<fastnet-backend-port> 公网不可连；embed JSON 返回 <https-luci-port> 同源 URL。

## 文件

- `/etc/config/nginx`：<https-luci-port> default_server，LE 证书，`include conf.d/*.locations`
- `/etc/nginx/conf.d/00-http.conf`：`server_names_hash_bucket_size 64`
- `/etc/nginx/conf.d/luci-common.locations`：Basic Auth + proxy + 安全头（无 HSTS）
- `/etc/nginx/conf.d/luci-hsts.locations`：HSTS，仅 <ddns-provider-b> 默认 server 引入
- `/etc/nginx/conf.d/<ddns-provider-a>.conf`：<ddns-provider-a> SNI server，自签证书，只 include common
- `/etc/nginx/luci.htpasswd`
- `/usr/bin/luci-public-cert`：LE 证书复制到稳定路径，缺失时自签兜底
- `/usr/bin/luci-<ddns-provider-a>-cert`：生成/检查 <ddns-provider-a> 自签证书（10 年，剩余 <30 天重新生成）
- `/usr/bin/luci-public-passwd`：重置 Basic Auth 密码
- `/etc/hotplug.d/acme/10-nginx`：ACME issued/renewed → 更新证书 + reload nginx
- `/etc/hotplug.d/iface/95-luci-acme`：WAN up 且证书不是 LE 时触发一次签发
- `/etc/fail2ban/filter.d/nginx-luci.conf`
- `/etc/fail2ban/filter.d/nginx-http-401.conf`
- `/etc/fail2ban/jail.d/luci.conf`
- `/usr/bin/luci-log-rotate`
- `/etc/uci-defaults/95-luci-public`：首次启动配置 nginx/acme/防火墙/密码/证书/cron
- `/etc/config/acme`：<ddns-provider-b> DNS-01，RSA 2048，token 从 DDNS 配置读取
- `/etc/nginx/conf.d/luci-common.locations`：<https-luci-port> 同源 FastNet `/webui/`、`/api/`、`/ping`、`/upload` 反代（LAN/Tailscale only）
- `/usr/lib/lua/luci/controller/fastnet.lua`：`action_embed` 返回 `https://host:<https-luci-port>/webui/`
- `/usr/lib/lua/luci/model/cbi/fastnet.lua`：Open Web UI 走 embed
- `/usr/lib/lua/luci/model/fastnet/card.lua`：QuickStart 卡片 API
- `/usr/lib/lua/luci/view/fastnet/status.htm`：CBI 链接带 `proto=`
- `/usr/share/fastnet/**`、`/www/luci-static/fastnet/**`：FastNet 插件/卡片（含 `?v=fastnet-<https-luci-port>`）
- `/etc/init.d/fastnet`、`/etc/config/fastnet`、`/etc/uci-defaults/99-fastnet`：FastNet 服务
- `/etc/uci-defaults/96-fastnet-https-card`：卡片 HTTPS/缓存补丁

## 验证（2026-12-09 真机）

- <ddns-provider-b>：无认证 401、Basic Auth 200；`openssl s_client -verify_return_error` → `Verify return code: 0 (ok)`；证书 `CN=<ddns-primary>`，issuer `YR2`。
- <ddns-provider-a>：`curl -k` 无认证 401、Basic Auth 200；证书 `CN=<ddns-backup>` 自签，SAN 正确，2036 到期。
- <ddns-provider-a> LuCI 登录：302 → `Secure` cookie → `/cgi-bin/luci/` 200。
- HSTS：<ddns-provider-b> 有；<ddns-provider-a> 无。
- fail2ban-regex：<ddns-provider-a> 的 401 行和 LuCI 403 行均匹配；jails 2 个 active。
- fw4 reload 后测试封禁仍保留；开机顺序已通过 S<http-port>/S95 + 禁用 firewall include 解决。
- 重复执行 `95-luci-public`：nginx 配置校验通过，两个域名仍 401/200。

## 回滚

1. 停用服务：`/etc/init.d/nginx stop; /etc/init.d/fail2ban stop; /etc/init.d/acme stop`（或 `disable`）。
2. 删除 WAN <https-luci-port> 规则：按 `name=Allow-LuCI-HTTPS` 找到 rule 索引，`uci delete firewall.@rule[n]`，`uci commit firewall`，`fw4 reload`。
3. 恢复 `/etc/config/nginx.pre-public-20261209` 及 `conf.d` 备份（真机有 `.pre-public-20261209` 备份；仓库有 git 历史）。
4. LAN/Tailscale 仍可用 <http-port>；SSH 仍走 Tailscale。

## 已知限制

- <ddns-provider-a> 自签证书浏览器会警告，这是预期；不要给 <ddns-provider-a> 加 HSTS。
- <ddns-provider-a> 无法自动续期公共证书；自签 10 年，`luci-<ddns-provider-a>-cert` 在缺失/过期前 30 天重新生成。
- DDNSTO 仍运行，能绕过本方案的 Basic Auth/fail2ban；如要求“唯一公网入口”，需停用 DDNSTO。
- 公网只开 <https-luci-port>；<http-port>/<https-port> 仍关闭。
- FastNet 同源路径仅 LAN/Tailscale；公网登录 <https-luci-port> LuCI 时 `/webui/` 返回 403，不提供测速。
- FastNet 复用 <https-luci-port> 证书：<ddns-provider-b> 为 LE；<ddns-provider-a> 为自签，首次需接受警告。
