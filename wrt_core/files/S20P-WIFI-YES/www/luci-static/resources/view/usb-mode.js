'use strict';
'require view';
'require form';
'require fs';
'require uci';
'require ui';

return view.extend({
	load: function() {
		var self = this;
		return uci.load('usb_mode').then(function() {
			self._prevMode = uci.get('usb_mode', 'main', 'mode') || 'usb3';
		});
	},

	render: function(data) {
		var m = new form.Map('usb_mode', _('USB 速率模式'),
			_('切换 USB 3.0 / 2.0。切换会短暂断开 USB 存储；脚本会先停止 aria2/Samba、卸载 /mnt/sd，切换后自动重新挂载并恢复服务。'));

		// Status display: humanized rendering of /usr/bin/usb-mode status
		// output ("mode=X port_disable=Y speed=Z"). Keep direct element
		// references: getElementById races DOM insertion (render returns
		// a Promise), which previously left the text stuck on 加载中.
		var statusBody = E('div', { id: 'usb-mode-status' }, _('加载中…'));
		var statusEl = E('div', { style: 'margin-top:1em' }, [
			E('strong', {}, _('当前状态：')),
			statusBody
		]);
		function renderStatus(out) {
			var mm = (out || '').match(/mode=(\S+).*port_disable=(\S+).*speed=(\S+)/);
			statusBody.textContent = '';
			function line(label, value, style) {
				var d = E('div', style ? { style: style } : {});
				d.appendChild(E('strong', {}, label + '：'));
				d.appendChild(document.createTextNode(value));
				statusBody.appendChild(d);
			}
			if (!mm) {
				statusBody.textContent = out || _('无法获取状态');
				return;
			}
			var mode = mm[1], disable = mm[2];
			var speedNum = parseInt(mm[3], 10);
			var modeLabel = mode === 'usb2' ? 'USB 2.0'
				: (mode === 'usb3' ? 'USB 3.0' : (mode === 'auto' ? '自动（按 USB 3.0）' : mode));
			var wantUsb2 = (mode === 'usb2');
			var actualUsb2 = (disable === '1' || speedNum === 480);
			line('配置模式', modeLabel + '（' + mode + '）');
			line('USB3 端口', disable === '1' ? '已禁用（设备回退到 USB2 总线）' : '已启用');
			line('设备实际速度', (speedNum === 5000) ? '5000 Mbps（USB 3.0 全速）'
				: ((speedNum === 480) ? '480 Mbps（USB 2.0 高速）' : mm[3]));
			if (wantUsb2 === actualUsb2) {
				line('生效状态', '已生效，配置与实际一致', 'color:#2e7d32');
			} else {
				line('生效状态', '⚠ 配置与实际不一致：配置已保存新模式，但硬件仍是旧模式',
					'color:#c62828;font-weight:bold');
			}
		}
		function fillStatus() {
			return fs.exec('/usr/bin/usb-mode', ['status']).then(function(res) {
				renderStatus(res && res.stdout ? res.stdout.trim() : '');
			}).catch(function() {
				statusBody.textContent = _('无法获取状态');
			});
		}
		this._refreshUsbStatus = fillStatus;
		fillStatus();
		setTimeout(fillStatus, 3000);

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
			// Place the status line inside the USB controller section,
			// below the mode selector, not above the form title.
			var sec = (formEl && formEl.querySelector) ? formEl.querySelector('.cbi-section') : null;
			if (sec) {
				sec.appendChild(statusEl);
				return formEl;
			}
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
		var self = this;
		return this.super('handleSaveApply', [ev, mode]).then(function() {
			// The form save above already persisted the new mode to UCI.
			// usb-mode apply reads UCI as the requested mode; if the
			// hardware switch then fails (busy disk, maintenance lock),
			// UCI and hardware diverge. Treat non-zero exit as failure
			// and roll UCI back so config always matches reality.
			return fs.exec('/usr/bin/usb-mode', [ 'apply' ]);
		}).then(function(res) {
			if (!res || res.code !== 0) {
				throw new Error(((res && (res.stderr || res.stdout)) || '').trim() || 'apply failed');
			}
			var out = res.stdout ? res.stdout.trim() : '';
			ui.addNotification(null, E('p', {}, _('USB 模式已应用') + (out ? '：' + out : '')), 'info');
			if (self._refreshUsbStatus) self._refreshUsbStatus();
		}).catch(function(err) {
			var prev = self._prevMode || 'usb3';
			uci.set('usb_mode', 'main', 'mode', prev);
			return uci.save().then(function() {
				return uci.apply();
			}).then(function() {
				ui.addNotification(null, E('p', {}, _('USB 模式切换失败，已回滚配置：') + err), 'error');
				if (self._refreshUsbStatus) self._refreshUsbStatus();
			}).catch(function() {
				ui.addNotification(null, E('p', {}, _('USB 模式切换失败：') + err), 'error');
			});
		});
	}
});
