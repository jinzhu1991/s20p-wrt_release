# 公网 LuCI：HTTPS + Basic Auth + fail2ban（2026-12-09）

## 目标

- 公网只开 **8443/tcp**，LuCI 必须 HTTPS + Basic Auth + fail2ban。
- LAN/Tailscale 访问保持原样；SSH 不对公网开放。
- 双域名双保险：
  - `saldm.dynv6.net`：Let's Encrypt，自动续期。
  - `saldm.f3322.net`：自签证书（家宽 80/443 被封，3322 只支持 A 记录，拿不到公共证书）。

## 最终架构

```text
Internet
  └─ 8443/TCP nginx
       ├─ SNI saldm.dynv6.net → Let's Encrypt RSA
       │    (YR2 ← Root YR ← ISRG Root X1)
       ├─ SNI saldm.f3322.net → 自签证书
       │    (CN/SAN=saldm.f3322.net, 2036 到期, 不发 HSTS)
       ├─ Basic Auth (saldm-OWRT)
       ├─ fail2ban：401 / LuCI 403 → nftables drop 8443
       └─ proxy → 127.0.0.1:80 uhttpd/LuCI
```

- `uhttpd` 继续只监听 80，WAN 不放 80/443。
- 公网防火墙只有 8443/tcp；22/7681/9090/9080 均不公网。
- DDNSTO 仍在运行，是另一条入口，不受本方案 Basic Auth/fail2ban 保护；如要求“唯一公网入口”，需单独停用 DDNSTO。

## 域名与证书

### dynv6（干净 HTTPS / 自动续期）

- 域名：`saldm.dynv6.net`
- 校验：DNS-01，复用 `/etc/config/ddns` 里的 dynv6 token。
- 证书：Let's Encrypt，当前 **RSA 2048**，链 `YR2 ← Root YR ← ISRG Root X1`。
- 续期：
  - cron：`0 0 * * * /etc/init.d/acme renew`
  - ACME hotplug：`/etc/hotplug.d/acme/10-nginx`，在 `issued` / `renewed` 后更新 `/etc/nginx/luci-public.crt` 并 reload nginx。
  - 兜底 cron：`10 0 * * * /usr/bin/luci-public-cert && /etc/init.d/nginx reload`。
- 为什么用 RSA：2026 年 Let's Encrypt 默认 EC 证书走新的 Generation Y 根（`YE2 ← Root YE`），部分 Firefox 不信任；RSA 走 `YR2 ← Root YR ← ISRG Root X1`，X1 是 Firefox 早已信任的老根，兼容性更好。
- 当前证书：`notAfter=2027-03-09`，`Le_NextRenewTime=2027-02-07`。

### f3322（国内主入口 / 自签）

- 域名：`saldm.f3322.net`
- 3322 面板只有 A 记录、泛域名、MX；没有 CNAME/TXT/AAAA。
- 家宽 80/443 均被封，HTTP-01 和 TLS-ALPN-01 都超时，无法签公共证书。
- 证书：自签 RSA 2048，`CN/SAN=saldm.f3322.net`，10 年（到 2036-12-06）。
- **不发 HSTS**：否则浏览器记住 HSTS 后无法再点击“继续访问”跳过自签警告。
- 浏览器首次访问需要“高级 → 继续访问”；之后输入 Basic Auth 和 LuCI 登录。

## Basic Auth

- 用户名：`saldm-OWRT`
- 密码：24 位随机强密码，保存在设备 `/root/luci-public-password.txt`（600）；本次已在对话中交付。
- 重置：`luci-public-passwd`，会生成新密码并写回 `/root/luci-public-password.txt`。
- htpasswd：`/etc/nginx/luci.htpasswd`（600）。

## fail2ban

- 版本 1.1.0，nftables 独立表 `inet f2b-table`，只 drop 8443。
- Jails：
  - `nginx-http-auth`：`/var/log/nginx/luci-error.log` 的 Basic Auth 失败。
  - `nginx-luci`：`/var/log/nginx/luci-access.log` 的 `POST /cgi-bin/luci` 403。
- 参数：`maxretry=5`、`findtime=10m`、`bantime=1h`，递增到 1w；`ignoreip` 含 `127.0.0.1`、`192.168.100.0/24`、`100.64.0.0/10`。
- 防火墙的 `/etc/firewall.fail2ban` include 已禁用：避免开机 S19 早于 nginx S80 启动 fail2ban，导致日志文件不存在；`inet f2b-table` 在 fw4 reload 后仍保留，不需要该 include。
- 测试：`fail2ban-regex` 对 f3322 的 401 行、LuCI 403 行均匹配；两个 jail 均为 active。

## 文件

- `/etc/config/nginx`：8443 default_server，LE 证书，`include conf.d/*.locations`
- `/etc/nginx/conf.d/00-http.conf`：`server_names_hash_bucket_size 64`
- `/etc/nginx/conf.d/luci-common.locations`：Basic Auth + proxy + 安全头（无 HSTS）
- `/etc/nginx/conf.d/luci-hsts.locations`：HSTS，仅 dynv6 默认 server 引入
- `/etc/nginx/conf.d/f3322.conf`：f3322 SNI server，自签证书，只 include common
- `/etc/nginx/luci.htpasswd`
- `/usr/bin/luci-public-cert`：LE 证书复制到稳定路径，缺失时自签兜底
- `/usr/bin/luci-f3322-cert`：生成/检查 f3322 自签证书（10 年，剩余 <30 天重新生成）
- `/usr/bin/luci-public-passwd`：重置 Basic Auth 密码
- `/etc/hotplug.d/acme/10-nginx`：ACME issued/renewed → 更新证书 + reload nginx
- `/etc/hotplug.d/iface/95-luci-acme`：WAN up 且证书不是 LE 时触发一次签发
- `/etc/fail2ban/filter.d/nginx-luci.conf`
- `/etc/fail2ban/jail.d/luci.conf`
- `/etc/uci-defaults/95-luci-public`：首次启动配置 nginx/acme/防火墙/密码/证书/cron
- `/etc/config/acme`：dynv6 DNS-01，RSA 2048，token 从 DDNS 配置读取

## 验证（2026-12-09 真机）

- dynv6：无认证 401、Basic Auth 200；`openssl s_client -verify_return_error` → `Verify return code: 0 (ok)`；证书 `CN=saldm.dynv6.net`，issuer `YR2`。
- f3322：`curl -k` 无认证 401、Basic Auth 200；证书 `CN=saldm.f3322.net` 自签，SAN 正确，2036 到期。
- f3322 LuCI 登录：302 → `Secure` cookie → `/cgi-bin/luci/` 200。
- HSTS：dynv6 有；f3322 无。
- fail2ban-regex：f3322 的 401 行和 LuCI 403 行均匹配；jails 2 个 active。
- fw4 reload 后测试封禁仍保留；开机顺序已通过 S80/S95 + 禁用 firewall include 解决。
- 重复执行 `95-luci-public`：nginx 配置校验通过，两个域名仍 401/200。

## 回滚

1. 停用服务：`/etc/init.d/nginx stop; /etc/init.d/fail2ban stop; /etc/init.d/acme stop`（或 `disable`）。
2. 删除 WAN 8443 规则：按 `name=Allow-LuCI-HTTPS` 找到 rule 索引，`uci delete firewall.@rule[n]`，`uci commit firewall`，`fw4 reload`。
3. 恢复 `/etc/config/nginx.pre-public-20261209` 及 `conf.d` 备份（真机有 `.pre-public-20261209` 备份；仓库有 git 历史）。
4. LAN/Tailscale 仍可用 80；SSH 仍走 Tailscale。

## 已知限制

- f3322 自签证书浏览器会警告，这是预期；不要给 f3322 加 HSTS。
- f3322 无法自动续期公共证书；自签 10 年，`luci-f3322-cert` 在缺失/过期前 30 天重新生成。
- DDNSTO 仍运行，能绕过本方案的 Basic Auth/fail2ban；如要求“唯一公网入口”，需停用 DDNSTO。
- 公网只开 8443；80/443 仍关闭。
