'use strict';
'require view';
'require fs';
'require ui';

var CONF = '/etc/notify.conf';

var FORMATS = [
	[ 'auto', '自动识别（按 URL）' ],
	[ 'mattermost', 'Mattermost' ],
	[ 'slack', 'Slack' ],
	[ 'discord', 'Discord' ],
	[ 'feishu', '飞书 / Lark' ],
	[ 'dingtalk', '钉钉' ],
	[ 'gotify', 'Gotify' ],
	[ 'ntfy', 'ntfy' ],
	[ 'generic', '自定义模板' ]
];

function parse(text) {
	var out = {};
	(text || '').split(/\r?\n/).forEach(function(line) {
		var m = line.match(/^\s*([A-Z_]+)\s*=\s*(.*)\s*$/);
		if (!m)
			return;
		var v = m[2].trim();
		if ((v.charAt(0) === "'" && v.charAt(v.length - 1) === "'") ||
		    (v.charAt(0) === '"' && v.charAt(v.length - 1) === '"'))
			v = v.substring(1, v.length - 1);
		out[m[1]] = v;
	});
	return out;
}

function quote(value) {
	return "'" + String(value || '').replace(/'/g, "'\\''") + "'";
}

function build(o) {
	return '# S20P unified notification config (managed by LuCI)\n' +
		'WEBHOOK_URL=' + quote(o.url) + '\n' +
		'WEBHOOK_FORMAT=' + quote(o.format) + '\n' +
		'WEBHOOK_TEMPLATE=' + quote(o.template) + '\n' +
		'WEBHOOK_HEADERS=' + quote(o.headers) + '\n' +
		'WEBHOOK_PROXY=' + quote(o.proxy) + '\n' +
		'WEBHOOK_SECRET=' + quote(o.secret) + '\n' +
		'GAP=' + (parseInt(o.gap, 10) || 900) + '\n' +
		'GAP_CRIT=' + (parseInt(o.crit, 10) || 3600) + '\n';
}

return view.extend({
	load: function() {
		return fs.read(CONF).catch(function() { return ''; });
	},

	render: function(text) {
		var cfg = parse(text);
		var url = E('input', {
			type: 'text', value: cfg.WEBHOOK_URL || '',
			placeholder: 'https://mattermost.example/hooks/... 或 https://oapi.dingtalk.com/robot/send?access_token=...',
			style: 'width:100%'
		});
		var format = E('select', { class: 'cbi-input-select' },
			FORMATS.map(function(f) {
				return E('option', { value: f[0], selected: (cfg.WEBHOOK_FORMAT || 'auto') === f[0] }, f[1]);
			}));
		var template = E('textarea', {
			rows: '3', style: 'width:100%;font-family:monospace',
			placeholder: '{"chat_id":"123","text":"{message_json}"}'
		}, cfg.WEBHOOK_TEMPLATE || '');
		var headers = E('input', {
			type: 'text', value: cfg.WEBHOOK_HEADERS || '',
			placeholder: 'Authorization: Bearer xxx;X-Custom: y', style: 'width:100%'
		});
		var proxy = E('input', {
			type: 'text', value: cfg.WEBHOOK_PROXY || '',
			placeholder: 'http://127.0.0.1:7890（可留空）', style: 'width:100%'
		});
		var secret = E('input', {
			type: 'password', value: cfg.WEBHOOK_SECRET || '',
			placeholder: '钉钉加签 / 飞书签名校验的密钥（可留空）', style: 'width:100%'
		});
		var gap = E('input', { type: 'number', value: cfg.GAP || '900', min: '0', style: 'width:12em' });
		var crit = E('input', { type: 'number', value: cfg.GAP_CRIT || '3600', min: '0', style: 'width:12em' });
		var status = E('p', { class: 'cbi-value-description' },
			_('支持 Mattermost / Slack / Discord / 飞书 / 钉钉 / Gotify / ntfy / 自定义模板。WARN/CRIT 推送，INFO 只写本地日志。'));

		function save() {
			return fs.write(CONF, build({
				url: url.value,
				format: format.value,
				template: (template.value || '').replace(/\r?\n/g, ' '),
				headers: headers.value,
				proxy: proxy.value,
				secret: secret.value,
				gap: gap.value,
				crit: crit.value
			}), 384);
		}

		var saveBtn = E('button', { class: 'cbi-button cbi-button-apply' }, _('保存'));
		saveBtn.addEventListener('click', function() {
			save().then(function() {
				ui.addNotification(null, E('p', {}, _('通知配置已保存')), 'info');
			}).catch(function(err) {
				ui.addNotification(null, E('p', {}, _('保存失败：') + err), 'error');
			});
		});

		var testBtn = E('button', { class: 'cbi-button cbi-button-action' }, _('保存并发送测试'));
		testBtn.addEventListener('click', function() {
			if (!String(url.value || '').trim()) {
				ui.addNotification(null, E('p', {}, _('请先填写 Webhook URL')), 'error');
				return;
			}
			save().then(function() {
				return fs.exec('/usr/bin/notify.sh', [ '--test' ]);
			}).then(function(res) {
				var out = (res && res.stdout) ? res.stdout.trim() : '';
				ui.addNotification(null, E('p', {}, _('测试通知已发送') + (out ? '：' + out : '')), 'info');
			}).catch(function(err) {
				ui.addNotification(null, E('p', {}, _('测试失败：') + err), 'error');
			});
		});

		return E('div', { class: 'cbi-map' }, [
			E('h2', {}, _('通知渠道')),
			E('div', { class: 'cbi-map-descr' },
				_('统一通知由 /usr/bin/notify.sh 处理；失败消息会进入队列，由 cron 每 10 分钟重试。')),
			E('div', { class: 'cbi-section' }, [
				E('div', { class: 'cbi-value' }, [
					E('label', { class: 'cbi-value-title' }, _('Webhook URL')),
					E('div', { class: 'cbi-value-field' }, url)
				]),
				E('div', { class: 'cbi-value' }, [
					E('label', { class: 'cbi-value-title' }, _('格式')),
					E('div', { class: 'cbi-value-field' }, format)
				]),
				E('div', { class: 'cbi-value' }, [
					E('label', { class: 'cbi-value-title' }, _('自定义模板')),
					E('div', { class: 'cbi-value-field' }, [ template,
						E('div', { class: 'cbi-value-description' },
							_('仅“自定义模板”使用。占位符：{message} {message_json} {level} {tag} {time} {host}')) ])
				]),
				E('div', { class: 'cbi-value' }, [
					E('label', { class: 'cbi-value-title' }, _('额外请求头')),
					E('div', { class: 'cbi-value-field' }, [ headers,
						E('div', { class: 'cbi-value-description' },
							_('可选，多个用英文分号分隔；保存时会自动加引号。')) ])
				]),
				E('div', { class: 'cbi-value' }, [
					E('label', { class: 'cbi-value-title' }, _('代理')),
					E('div', { class: 'cbi-value-field' }, proxy)
				]),
				E('div', { class: 'cbi-value' }, [
					E('label', { class: 'cbi-value-title' }, _('签名密钥')),
					E('div', { class: 'cbi-value-field' }, [ secret,
						E('div', { class: 'cbi-value-description' },
							_('钉钉“加签”或飞书“签名校验”的密钥；留空则按普通 Webhook 发送。')) ])
				]),
				E('div', { class: 'cbi-value' }, [
					E('label', { class: 'cbi-value-title' }, _('WARN 防抖（秒）')),
					E('div', { class: 'cbi-value-field' }, gap)
				]),
				E('div', { class: 'cbi-value' }, [
					E('label', { class: 'cbi-value-title' }, _('CRIT 防抖（秒）')),
					E('div', { class: 'cbi-value-field' }, crit)
				]),
				E('div', { class: 'cbi-page-actions' }, [ saveBtn, ' ', testBtn ]),
				status
			])
		]);
	}
});
