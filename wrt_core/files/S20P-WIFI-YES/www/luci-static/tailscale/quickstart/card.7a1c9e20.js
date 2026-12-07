import {
	defineComponent,
	h,
	ref,
	onMounted,
	onUnmounted
} from '/luci-static/quickstart/card-runtime-v1.js';

export const apiVersion = 1;

function formatBytes(value) {
	let n = Number(value) || 0;
	const units = [ 'B', 'KB', 'MB', 'GB', 'TB' ];
	let i = 0;

	while (n >= 1024 && i < units.length - 1) {
		n /= 1024;
		i++;
	}

	return (i ? n.toFixed(1) : n.toFixed(0)) + ' ' + units[i];
}

function formatRate(value) {
	return formatBytes(value) + '/s';
}

export default defineComponent({
	props: {
		context: {
			type: Object,
			required: true
		}
	},

	setup(props) {
		const context = props.context;
		const data = ref({ peers: [], online: 0, total: 0, ipv4: '' });
		const previous = {};
		let previousAt = Date.now();
		let timer = null;

		async function load() {
			try {
				const result = await context.request('/summary');
				const peers = Array.isArray(result.peers) ? result.peers : [];
				const now = Date.now();
				const elapsed = Math.max((now - previousAt) / 1000, 0.001);

				for (const peer of peers) {
					const old = previous[peer.id] || {};
					const rx = Number(peer.rx) || 0;
					const tx = Number(peer.tx) || 0;

					peer.rxRate = old.rx === undefined ? 0 : Math.max((rx - old.rx) / elapsed, 0);
					peer.txRate = old.tx === undefined ? 0 : Math.max((tx - old.tx) / elapsed, 0);
					previous[peer.id] = { rx: rx, tx: tx };
				}

				previousAt = now;
				data.value = {
					peers: peers,
					online: result.online || 0,
					total: result.total || peers.length,
					ipv4: result.ipv4 || '',
					domain: result.domain_name || ''
				};
			} catch (e) {
				// Keep the last good snapshot while the service is restarting.
			}
		}

		onMounted(function() {
			load();
			timer = setInterval(load, 3000);
		});

		onUnmounted(function() {
			if (timer)
				clearInterval(timer);
		});

		return function() {
			const current = data.value || {};
			const peers = (current.peers || [])
				.filter(function(peer) { return peer.online; })
				.sort(function(a, b) {
					return (b.rxRate + b.txRate) - (a.rxRate + a.txRate);
				})
				.slice(0, context.form === 'summary' ? 2 : 4);

			const rows = peers.map(function(peer) {
				return h('div', {
					style: 'display:flex;justify-content:space-between;gap:8px;font-size:12px;line-height:1.7'
				}, [
					h('span', {
						style: 'overflow:hidden;text-overflow:ellipsis;white-space:nowrap'
					}, peer.hostname || peer.ip || peer.id),
					h('span', {
						style: 'white-space:nowrap;opacity:.8'
					}, '↓' + formatRate(peer.rxRate) + '  ↑' + formatRate(peer.txRate))
				]);
			});

			const body = rows.length ? rows : [
				h('div', { style: 'font-size:12px;opacity:.65' }, '暂无在线节点')
			];

			if (context.form === 'summary') {
				return h('div', {
					style: 'display:flex;flex-direction:column;gap:5px;height:100%;justify-content:center'
				}, [
					h('div', {
						style: 'display:flex;justify-content:space-between;align-items:baseline;gap:8px'
					}, [
						h('strong', {}, 'Tailscale'),
						h('span', { style: 'font-size:12px;opacity:.7' },
							current.online + '/' + current.total + ' 在线')
					]),
					...body
				]);
			}

			return h('div', {
				style: 'display:flex;flex-direction:column;gap:8px;height:100%;min-height:0'
			}, [
				h('div', {
					style: 'display:flex;justify-content:space-between;align-items:baseline;gap:8px'
				}, [
					h('strong', {}, 'Tailscale 流量'),
					h('span', { style: 'font-size:12px;opacity:.7' },
						current.online + '/' + current.total + ' 在线')
				]),
				h('div', { style: 'font-size:12px;opacity:.65' }, current.ipv4 || ''),
				...body,
				h('a', {
					href: '/cgi-bin/luci/admin/vpn/tailscale-traffic',
					target: '_blank',
					style: 'font-size:12px;margin-top:auto;color:var(--qs-card-accent,#553afe);text-decoration:none'
				}, '查看全部 →')
			]);
		};
	}
});
