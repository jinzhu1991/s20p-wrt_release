'use strict';
'require view';
'require form';
'require fs';
'require uci';
'require ui';

return view.extend({
	load: function() {
		return uci.load('usb_mode');
	},

	render: function(data) {
		var m = new form.Map('usb_mode', _('USB 速率模式'),
			_('切换 USB 3.0 / 2.0。切换会短暂断开 USB 存储；脚本会先停止 aria2/Samba、卸载 /mnt/sd，切换后自动重新挂载并恢复服务。'));

		// Status display: current mode/port/speed from /usr/bin/usb-mode status
		var statusEl = E('p', { style: 'margin-bottom:1em' }, [
			E('strong', {}, _('当前状态：')),
			E('span', { id: 'usb-mode-status' }, _('加载中…'))
		]);
		fs.exec('/usr/bin/usb-mode', ['status']).then(function(res) {
			var el = document.getElementById('usb-mode-status');
			if (el && res && res.stdout) {
				el.textContent = res.stdout.trim();
			}
		}).catch(function() {
			var el = document.getElementById('usb-mode-status');
			if (el) el.textContent = _('无法获取状态');
		});

		var s = m.section(form.NamedSection, 'main', 'usb_mode', _('USB 控制器'));
		s.anonymous = true;

		var o = s.option(form.ListValue, 'mode', _('模式'));
		o.value('usb3', _('USB 3.0（默认，最高 5000 Mbps）'));
		o.value('usb2', _('USB 2.0（480 Mbps，兼容性优先）'));
		o.value('auto', _('自动（通常为 3.0）'));
		o.default = 'usb3';
		o.rmempty = false;

		var rendered = m.render();
		var wrapStatus = function(formEl) {
			var wrap = E('div', {});
			wrap.appendChild(statusEl);
			wrap.appendChild(formEl);
			return wrap;
		};
		if (rendered && typeof rendered.then === 'function') {
			return rendered.then(wrapStatus);
		}
		return wrapStatus(rendered);
	},

	handleSaveApply: function(ev, mode) {
		return this.super('handleSaveApply', [ev, mode]).then(function() {
			return fs.exec('/usr/bin/usb-mode', [ 'apply' ]);
		}).then(function(res) {
			var out = (res && res.stdout) ? res.stdout.trim() : '';
			ui.addNotification(null, E('p', {}, _('USB 模式已应用') + (out ? '：' + out : '')), 'info');
		}).catch(function(err) {
			ui.addNotification(null, E('p', {}, _('USB 模式切换失败：') + err), 'error');
		});
	}
});
