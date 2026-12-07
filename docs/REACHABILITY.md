# 网络可达性磁贴（2026-12-07）

QuickStart 首页第二个自定义磁贴，用于一眼判断当前网络对各代表性站点的可达性。

## 站点

```text
百度         https://www.baidu.com
腾讯         https://www.qq.com
阿里云       https://www.aliyun.com
微软         https://www.microsoft.com
苹果         https://www.apple.com
谷歌         https://www.google.com
维基百科     https://zh.wikipedia.org
GitHub       https://github.com
OpenAI       https://api.openai.com
YouTube      https://www.youtube.com
```

## 状态规则

```text
HTTP 2xx/3xx   可达（绿色）
HTTP 4xx/5xx   受限（琥珀色）
000 / 超时     不可达（红色）
```

- 使用浏览器 User-Agent，避免腾讯等站点对 curl 默认 UA 返回 501
- `--max-time 8 --connect-timeout 4`，10 个站点并行探测
- OpenAI 常见 421，会显示“受限”，不是网络完全不可达

## 实现

```text
/usr/bin/reachability-check                         探测脚本，写 /tmp/reachability.json
/usr/lib/lua/luci/controller/reachability_card.lua  LuCI 数据接口
/www/luci-static/reachability/quickstart/card.6c2f8a31.js  磁贴前端
/usr/share/quickstart/cards.d/reachability.json      磁贴清单
```

接口：

```text
/cgi-bin/luci/admin/services/reachability/card/summary
```

缓存：

- 探测结果写入 `/tmp/reachability.json`
- 默认每 300 秒（5 分钟）探测一次；可在磁贴“编辑站点”里自由填写分钟数（0 表示关闭自动刷新）
- 探测有 `/tmp/reachability.lock`，不会重复并发
- 磁贴每 5 秒读取缓存；只有缓存过期或点“刷新”才触发探测
- 首次打开显示“正在检测”，约 4～8 秒后出结果



## 自定义站点

磁贴右上角“编辑站点”可以增删/修改测试站点，最多 20 个，最少 1 个。

- 配置保存在 `/etc/config/reachability`
- 每个站点包含 `name`、`short`、`url`
- 支持“恢复默认”
- 支持自由填写自动刷新间隔：0～10080 分钟；0 = 关闭自动刷新
- 支持右上角“刷新”按钮立即探测
- 保存后立即触发一次新探测
- URL 只接受 `http://` 或 `https://`
- 名称不能包含引号、反斜杠、竖线

数据接口：

```text
GET  /cgi-bin/luci/admin/services/reachability/card/sites
POST /cgi-bin/luci/admin/services/reachability/card/sites
POST /cgi-bin/luci/admin/services/reachability/card/reset
POST /cgi-bin/luci/admin/services/reachability/card/refresh
```

自动刷新为 0 时，不会因为缓存过期而探测；仍可点“刷新”立即检测。

## 构建

文件都在 `wrt_core/files/S20P-WIFI-YES/` 覆盖层，`build.sh` 会整体注入固件，不需要额外安装包。

## 已知限制

- 检测的是**路由器到站点的 HTTP(S) 可达性**，不是浏览器端完整页面加载
- 通过 OpenClash/Tailscale 等代理路径时，结果反映路由器当前出口
- 4xx/5xx 归为“受限”，因为 TCP/TLS/HTTP 已经连通，但站点拒绝了请求
- 首次检测需要几秒；后续按设置的间隔使用缓存
- 卡片每 5 秒只是读取缓存，不会每 5 秒发起探测
