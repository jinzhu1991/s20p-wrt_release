# 通知渠道（多格式 Webhook）说明

更新时间：2026-12-07
实现：`/usr/bin/notify.sh` + LuCI `系统 → 通知渠道`

## 1. 支持的格式

| `WEBHOOK_FORMAT` | 发送的 body | 适用 |
|---|---|---|
| `auto` | 按 URL 识别，识别不到用 `{"text":"..."}` | 推荐默认 |
| `mattermost` | `{"text":"..."}` | Mattermost Incoming Webhook |
| `slack` | `{"text":"..."}` | Slack Incoming Webhook |
| `discord` | `{"content":"..."}` | Discord Webhook |
| `feishu` | `{"msg_type":"text","content":{"text":"..."}}` | 飞书/Lark 自定义机器人 |
| `dingtalk` | `{"msgtype":"text","text":{"content":"..."}}` | 钉钉自定义机器人（关键词/IP 白名单模式） |
| `gotify` | `{"title":"...","message":"..."}` | Gotify（token 在 URL 里） |
| `ntfy` | 纯文本（`text/plain`） | ntfy（自建也需手动指定格式） |
| `generic` | 你的 `WEBHOOK_TEMPLATE` | Telegram、自建服务、任意 JSON |

## 2. 快速配置

镜像自带 `/etc/notify.conf` 默认模板（含注释和示例，权限 600），可直接编辑或经 LuCI 保存。

LuCI → **系统 → 通知渠道**：

1. 填 Webhook URL；
2. 格式选“自动识别”或对应平台；
3. 需要自定义 body 时选“自定义模板”，填模板；
4. 需要鉴权时填“额外请求头”，多个用 `;` 分隔；
5. 保存并发送测试。

CLI 等价示例：

```sh
# Slack
uci -q delete notify 2>/dev/null
cat >/etc/notify.conf <<'EOF'
WEBHOOK_URL='https://hooks.slack.com/services/xxx/yyy/zzz'
WEBHOOK_FORMAT='slack'
GAP=900
GAP_CRIT=3600
EOF
chmod 600 /etc/notify.conf
/usr/bin/notify.sh --test
```

## 3. 自定义模板

占位符：

| 占位符 | 含义 |
|---|---|
| `{message}` | 原始消息（已把换行压成空格） |
| `{message_json}` | JSON 转义后的消息（**放在 JSON 字符串里用这个**） |
| `{level}` | INFO / WARN / CRIT |
| `{tag}` | 标签，如 TEST、USB |
| `{time}` | 时间 |
| `{host}` | 主机名 |

示例（Telegram）：

```sh
WEBHOOK_URL='https://api.telegram.org/bot<token>/sendMessage'
WEBHOOK_FORMAT='generic'
WEBHOOK_TEMPLATE='{"chat_id":"123456","text":"{message_json}"}'
```

示例（自建服务 + Bearer）：

```sh
WEBHOOK_HEADERS='Authorization: Bearer xxxx;X-Source: s20p'
```

## 3.1 钉钉加签 / 飞书签名

镜像已内置签名支持，不需要第三方脚本。给对应服务填 `WEBHOOK_SECRET` 即可：

| 平台 | 签名方式 | 需要配置 |
|---|---|---|
| 钉钉 | URL 追加 `timestamp` + `sign`（HMAC-SHA256 + Base64，毫秒时间戳） | `WEBHOOK_SECRET` = 机器人“加签”密钥 |
| 飞书 | body 增加 `timestamp` + `sign`（HMAC-SHA256 + Base64，秒时间戳） | `WEBHOOK_SECRET` = 机器人“签名校验”密钥 |

实现细节（便于排障）：

```text
string_to_sign = timestamp + "\n" + secret
sign = Base64(HMAC-SHA256(key=secret, data=string_to_sign))
```

- 依赖 `/usr/bin/openssl`（`openssl-util` 已内置）；
- 签名失败（缺 openssl/密钥错误）会记为 `webhook=sign-error` 并进入队列，不会静默成功；
- 钉钉的 `sign` 会做 URL 编码（`+` `/` `=`）；
- 钉钉/飞书如果**没开**加签，`WEBHOOK_SECRET` 留空，按普通 Webhook 发送。

LuCI 页面“签名密钥”字段就是 `WEBHOOK_SECRET`，密码框显示；CLI 示例：

```sh
WEBHOOK_URL='https://oapi.dingtalk.com/robot/send?access_token=xxx'
WEBHOOK_FORMAT='dingtalk'
WEBHOOK_SECRET='SECxxxxxxxx'
```

```sh
WEBHOOK_URL='https://open.feishu.cn/open-apis/bot/v2/hook/xxx'
WEBHOOK_FORMAT='feishu'
WEBHOOK_SECRET='xxxxxxxx'
```

## 4. 失败判断与队列

- HTTP 2xx **且** 响应体不含错误（`errcode`/`code` 非 0、`ok=false`、`success=false`）才算成功；
- 失败消息写入 `notify-queue`，cron 每 10 分钟 `notify.sh --flush` 重试；
- 队列上限 50 条，超过按时间清理旧的；
- 本地日志优先 `/mnt/sd/logs` 或 `/mnt/sda1/logs`，其次 `/opt/logs`，最后 `/tmp/logs`；
- `notify.log` 超过 5MB 自动轮转为 `notify.log.1`。

## 5. 已知限制（必须知道）

1. **钉钉“加签”**：已支持，填 `WEBHOOK_SECRET` 即可（见 3.1）；不填则按关键词/IP 白名单模式发送。
2. **飞书签名校验**：已支持，填 `WEBHOOK_SECRET` 即可（见 3.1）；不填则按普通机器人发送。
3. **消息长度**：Slack/Discord/飞书对单条长度有限制，超长会被平台拒绝或截断；建议消息控制在 2000 字符内。
4. **代理**：路由器访问外网 webhook 需要代理时，填 `WEBHOOK_PROXY`（如 `http://127.0.0.1:7890`）。
5. **URL 自动识别**：自建 Mattermost 路径不一定是 `/hooks/`，识别不到时请手动选 `mattermost` 或 `generic`。
6. **配置引号**：`/etc/notify.conf` 是 shell source，含空格/分号/引号的值必须单引号包裹；LuCI 保存会自动处理。
7. **凭据安全**：Webhook URL 里可能带 token，`/etc/notify.conf` 权限 600；备份包含该文件，U 盘请妥善保管。

## 6. 验证

```sh
/usr/bin/notify.sh --test "S20P 测试"
tail -5 /tmp/logs/notify.log 2>/dev/null || tail -5 /mnt/sd/logs/notify.log
ls /tmp/logs/notify-queue 2>/dev/null | wc -l
```

在路由器上抓包不是必须的；用各平台的“测试”按钮或 mock webhook 看收到的 body 即可。
