'use strict';
'require view';
'require rpc';
'require dom';

var callStatus = rpc.declare({
	object: 'tailscale',
	method: 'get_status'
});

function formatBytes(value) {
	var n = Number(value) || 0;
	var units = [ 'B', 'KB', 'MB', 'GB', 'TB' ];
	var i = 0;

	if (n <= 0)
		return '0 B';

	while (n >= 1024 && i < units.length - 1) {
		n /= 1024;
		i++;
	}

	return (i ? n.toFixed(2) : n.toFixed(0)) + ' ' + units[i];
}

function formatRate(value) {
	return formatBytes(value) + '/s';
}

function firstAddress(value) {
	return String(value || '').split('<br>')[0] || '-';
}

function connectionText(peer) {
	var address = peer.linkadress || '';

	if (!address)
		return '-';

	return address.indexOf(':') >= 0 ? '直连 ' + address : '中继 ' + address;
}

return view.extend({
	load: function() {
		return callStatus();
	},

	render: function(status) {
		var previous = {};
		var prevSelf = null;
		var previousAt = Date.now();
		var tbody = E('tbody');
		var summary = E('div', { 'class': 'cbi-value' });

		var table = E('table', { 'class': 'table cbi-table' }, [
			E('thead', {}, [
				E('tr', { 'class': 'cbi-table-header' }, [
					E('th', {}, '状态'),
					E('th', {}, '节点'),
					E('th', {}, 'Tailscale IP'),
					E('th', {}, '连接'),
					E('th', {}, '下载'),
					E('th', {}, '上传'),
					E('th', {}, '最后在线')
				])
			]),
			tbody
		]);

		function update(current) {
			current = current || {};
			var now = Date.now();
			var elapsed = Math.max((now - previousAt) / 1000, 0.001);
			var peers = (current && current.peers) || {};
			var rows = [];
			var online = 0;
			var selfIp = (current && current.self && current.self.ipv4) || (current && current.ipv4) || '';

			Object.keys(peers).forEach(function(id) {
				var peer = peers[id] || {};
				if (selfIp && String(peer.ip || '').split('<br>')[0] === selfIp)
					return;
				var old = previous[id] || {};
				var rx = Number(peer.rx) || 0;
				var tx = Number(peer.tx) || 0;
				var rxRate = (old.rx !== undefined) ? Math.max((rx - old.rx) / elapsed, 0) : 0;
				var txRate = (old.tx !== undefined) ? Math.max((tx - old.tx) / elapsed, 0) : 0;

				if (peer.online)
					online++;

				rows.push({
					peer: peer,
					rx: rx,
					tx: tx,
					rxRate: rxRate,
					txRate: txRate
				});

				previous[id] = { rx: rx, tx: tx };
			});

			var self = (current && current.self) || {};
			var selfRx = Number(self.rx) || 0;
			var selfTx = Number(self.tx) || 0;
			var selfRxRate = prevSelf ? Math.max((selfRx - prevSelf.rx) / elapsed, 0) : 0;
			var selfTxRate = prevSelf ? Math.max((selfTx - prevSelf.tx) / elapsed, 0) : 0;
			prevSelf = { rx: selfRx, tx: selfTx };

			previousAt = now;

			rows.sort(function(a, b) {
				if (a.peer.online !== b.peer.online)
					return a.peer.online ? -1 : 1;

				return String(a.peer.hostname || '').localeCompare(String(b.peer.hostname || ''));
			});

			while (tbody.firstChild)
				tbody.removeChild(tbody.firstChild);

			tbody.appendChild(E('tr', { 'class': 'cbi-rowstyle-2' }, [
				E('td', {}, E('span', {
					'style': 'color:' + (current.status === 'running' ? 'green' : 'gray') + ';',
					'title': current.status === 'running' ? '在线' : '离线'
				}, current.status === 'running' ? '●' : '○')),
				E('td', {}, E('strong', {}, self.hostname || '本机')),
				E('td', {}, self.ipv4 || current.ipv4 || '-'),
				E('td', {}, '本机'),
				E('td', {}, [
					E('strong', {}, formatRate(selfRxRate)),
					E('div', { 'style': 'color:#777;font-size:90%;' }, '累计 ' + formatBytes(selfRx))
				]),
				E('td', {}, [
					E('strong', {}, formatRate(selfTxRate)),
					E('div', { 'style': 'color:#777;font-size:90%;' }, '累计 ' + formatBytes(selfTx))
				]),
				E('td', {}, current.status === 'running' ? '在线' : '-')
			]));

			rows.forEach(function(row) {
				var peer = row.peer;

				tbody.appendChild(E('tr', { 'class': 'cbi-rowstyle-1' }, [
					E('td', {}, E('span', {
						'style': 'color:' + (peer.online ? 'green' : 'gray') + ';',
						'title': peer.online ? '在线' : '离线'
					}, peer.online ? '●' : '○')),
					E('td', {}, E('strong', {}, peer.hostname || firstAddress(peer.ip))),
					E('td', {}, firstAddress(peer.ip)),
					E('td', {}, connectionText(peer)),
					E('td', {}, [
						E('strong', {}, formatRate(row.rxRate)),
						E('div', { 'style': 'color:#777;font-size:90%;' }, '累计 ' + formatBytes(row.rx))
					]),
					E('td', {}, [
						E('strong', {}, formatRate(row.txRate)),
						E('div', { 'style': 'color:#777;font-size:90%;' }, '累计 ' + formatBytes(row.tx))
					]),
					E('td', {}, peer.online ? '在线' : (peer.lastseen || '-'))
				]));
			});

			summary.replaceChildren(
				E('strong', {}, '本机 ' + (current.ipv4 || '-') + ' · ' +
					(current.domain_name || '-') + ' · ' +
					online + ' / ' + rows.length + ' 个节点在线'),
				E('div', { 'style': 'color:#555;font-size:90%;margin-top:2px;' },
					'本机 ↓ ' + formatRate(selfRxRate) + ' · ↑ ' + formatRate(selfTxRate))
			);
		}

		update(status || {});

		var timer = setInterval(function() {
			if (!tbody.isConnected) {
				clearInterval(timer);
				return;
			}

			callStatus().then(update).catch(function() {});
		}, 3000);

		return E('div', {}, [
			E('h2', {}, 'Tailscale 节点流量'),
			summary,
			E('p', {}, '每 3 秒刷新。速率按 Tailscale 节点的累计 Rx/Tx 差值计算；累计值在 tailscaled 重启后归零。'),
			table
		]);
	},

	handleSave: null,
	handleSaveApply: null,
	handleReset: null
});
