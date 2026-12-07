'use strict';
'require view';
'require fs';
'require ui';

var CONF = '/etc/notify.conf';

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

function build(url, gap, crit) {
	return '# S20P unified notification config (managed by LuCI)\n' +
		'WEBHOOK_URL=' + quote(url) + '\n' +
		'GAP=' + (parseInt(gap, 10) || 900) + '\n' +
		'GAP_CRIT=' + (parseInt(crit, 10) || 3600) + '\n';
}

return view.extend({
	load: function() {
		return fs.read(CONF).catch(function() { return ''; });
	},

	render: function(text) {
		var cfg = parse(text);
		var url = E('input', {
			type: 'text',
			value: cfg.WEBHOOK_URL || '',
			placeholder: 'https://mattermost.example/hooks/...',
			style: 'width:100%'
		});
		var gap = E('input', { type: 'number', value: cfg.GAP || '900', min: '0', style: 'width:12em' });
		var crit = E('input', { type: 'number', value: cfg.GAP_CRIT || '3600', min: '0', style: 'width:12em' });
		var status = E('p', { class: 'cbi-value-description' }, _('WARN/CRIT 会推送到 Mattermost；INFO 只写本地日志。'));

		function save() {
			return fs.write(CONF, build(url.value, gap.value, crit.value), 384);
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
			E('div', { class: 'cbi-map-descr' }, _('统一通知由 /usr/bin/notify.sh 处理；失败消息会进入队列，由 cron 每 10 分钟重试。')),
			E('div', { class: 'cbi-section' }, [
				E('div', { class: 'cbi-value' }, [
					E('label', { class: 'cbi-value-title' }, _('Mattermost Webhook URL')),
					E('div', { class: 'cbi-value-field' }, url)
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
