import {
	defineComponent,
	h,
	ref,
	onMounted,
	onUnmounted
} from '/luci-static/quickstart/card-runtime-v1.js';

export const apiVersion = 1;

const CSS = `
.qs-ts-card {
	--ts-accent: var(--qs-card-accent, #553afe);
	--ts-good: #1f9d68;
	--ts-muted: rgba(127,127,127,.72);
	--ts-line: rgba(127,127,127,.18);
	--ts-soft: rgba(127,127,127,.06);
	container-type: inline-size;
	display: flex;
	flex-direction: column;
	gap: 10px;
	height: 100%;
	min-height: 0;
	color: inherit;
	font: 13px/1.45 system-ui, -apple-system, "Segoe UI", sans-serif;
}
.qs-ts-card * { box-sizing: border-box; }
.qs-ts-card header { display:flex; align-items:flex-start; justify-content:space-between; gap:12px; }
.qs-ts-card h2 { margin:0; font-size:16px; line-height:1.2; font-weight:650; letter-spacing:-.01em; }
.qs-ts-card .sub { margin-top:3px; color:var(--ts-muted); font-size:11px; }
.qs-ts-card .pill { flex:none; display:inline-flex; align-items:center; gap:6px; padding:4px 9px; border:1px solid var(--ts-line); border-radius:999px; background:var(--ts-soft); color:var(--ts-muted); font-size:11px; white-space:nowrap; }
.qs-ts-card .dot { width:7px; height:7px; border-radius:50%; background:var(--ts-good); box-shadow:0 0 0 3px rgba(31,157,104,.12); }
.qs-ts-card .stats { display:flex; align-items:center; gap:22px; padding:8px 10px; border:1px solid var(--ts-line); border-radius:9px; background:var(--ts-soft); }
.qs-ts-card .stat { display:flex; flex-direction:column; gap:1px; min-width:0; }
.qs-ts-card .stat span { color:var(--ts-muted); font-size:10px; text-transform:uppercase; letter-spacing:.04em; }
.qs-ts-card .stat strong { font-size:15px; font-weight:650; font-variant-numeric:tabular-nums; white-space:nowrap; }
.qs-ts-card .stat.down strong { color:var(--ts-accent); }
.qs-ts-card .stat.up strong { color:var(--ts-good); }
.qs-ts-card .stat.idle strong { color:var(--ts-muted); font-weight:500; }
.qs-ts-card .peers { display:grid; grid-template-columns:repeat(auto-fit,minmax(230px,1fr)); gap:7px; min-height:0; overflow:hidden; }
.qs-ts-card .peer { min-width:0; padding:8px 10px; border:1px solid var(--ts-line); border-radius:8px; background:transparent; }
.qs-ts-card .peer-top { display:flex; align-items:center; gap:6px; min-width:0; }
.qs-ts-card .peer-top strong { overflow:hidden; text-overflow:ellipsis; white-space:nowrap; font-size:12px; font-weight:600; }
.qs-ts-card .peer-top .path { margin-left:auto; flex:none; color:var(--ts-muted); font-size:10px; }
.qs-ts-card .peer-ip { margin-top:1px; color:var(--ts-muted); font-size:10px; white-space:nowrap; overflow:hidden; text-overflow:ellipsis; }
.qs-ts-card .peer-rates { display:flex; gap:12px; margin-top:5px; font-variant-numeric:tabular-nums; font-size:11px; }
.qs-ts-card .peer-rates .down { color:var(--ts-accent); }
.qs-ts-card .peer-rates .up { color:var(--ts-good); }
.qs-ts-card .peer-rates .zero { color:var(--ts-muted); }
.qs-ts-card .empty { display:flex; align-items:center; justify-content:center; min-height:58px; border:1px dashed var(--ts-line); border-radius:8px; color:var(--ts-muted); font-size:12px; }
.qs-ts-card footer { display:flex; align-items:center; justify-content:space-between; gap:10px; margin-top:auto; color:var(--ts-muted); font-size:10px; }
.qs-ts-card footer a { color:var(--ts-accent); text-decoration:none; white-space:nowrap; }
.qs-ts-card.summary { gap:6px; }
.qs-ts-card.summary .stats { padding:6px 8px; gap:14px; }
.qs-ts-card.summary .stat strong { font-size:13px; }
.qs-ts-card.summary .peer { padding:6px 8px; }
.qs-ts-card.summary .peer-rates { margin-top:2px; }
@container (max-width: 520px) {
	.qs-ts-card .peers { grid-template-columns:1fr; }
	.qs-ts-card .stats { gap:14px; }
	.qs-ts-card .stat strong { font-size:13px; }
}
`;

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

function connectionText(peer) {
	const link = peer.link || '';

	if (!link)
		return '-';

	return link.indexOf(':') >= 0 ? '直连' : '中继 ' + link;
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
					peer.cumulative = formatBytes(rx) + ' ↓ / ' + formatBytes(tx) + ' ↑';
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
			const allPeers = current.peers || [];
			const onlinePeers = allPeers
				.filter(function(peer) { return peer.online; })
				.sort(function(a, b) {
					return (b.rxRate + b.txRate) - (a.rxRate + a.txRate);
				});
			const visiblePeers = onlinePeers.slice(0, context.form === 'summary' ? 2 : 6);
			const rxTotal = onlinePeers.reduce(function(sum, peer) { return sum + (peer.rxRate || 0); }, 0);
			const txTotal = onlinePeers.reduce(function(sum, peer) { return sum + (peer.txRate || 0); }, 0);
			const idle = rxTotal + txTotal <= 0;

			const stats = h('div', { class: 'stats' }, [
				h('div', { class: 'stat down' + (rxTotal > 0 ? '' : ' idle') }, [
					h('span', {}, '下载'),
					h('strong', {}, '↓ ' + formatRate(rxTotal))
				]),
				h('div', { class: 'stat up' + (txTotal > 0 ? '' : ' idle') }, [
					h('span', {}, '上传'),
					h('strong', {}, '↑ ' + formatRate(txTotal))
				]),
				h('div', { class: 'stat' }, [
					h('span', {}, '状态'),
					h('strong', {}, idle ? '空闲' : '传输中')
				])
			]);

			const peerNodes = visiblePeers.map(function(peer) {
				const idlePeer = (peer.rxRate || 0) + (peer.txRate || 0) <= 0;
				return h('div', { class: 'peer', title: peer.cumulative || '' }, [
					h('div', { class: 'peer-top' }, [
						h('span', { class: 'dot', style: 'width:6px;height:6px;box-shadow:none' }),
						h('strong', {}, peer.hostname || peer.ip || peer.id),
						h('span', { class: 'path' }, connectionText(peer))
					]),
					h('div', { class: 'peer-ip' }, peer.ip || ''),
					h('div', { class: 'peer-rates' + (idlePeer ? ' idle' : '') }, [
						h('span', { class: idlePeer ? 'zero' : 'down' }, '↓ ' + formatRate(peer.rxRate)),
						h('span', { class: idlePeer ? 'zero' : 'up' }, '↑ ' + formatRate(peer.txRate))
					])
				]);
			});

			const body = peerNodes.length ? peerNodes : [
				h('div', { class: 'empty' }, '暂无在线节点')
			];

			return h('div', { class: 'qs-ts-card' + (context.form === 'summary' ? ' summary' : '') }, [
				h('style', CSS),
				h('header', {}, [
					h('div', {}, [
						h('h2', {}, 'Tailscale 流量'),
						h('div', { class: 'sub' }, (current.ipv4 || '未获取地址') +
							(current.domain ? ' · ' + current.domain : ''))
					]),
					h('span', { class: 'pill' }, [
						h('span', { class: 'dot' }),
						(current.online || 0) + '/' + (current.total || 0) + ' 在线'
					])
				]),
				stats,
				h('div', { class: 'peers' }, body),
				h('footer', {}, [
					h('span', {}, '每 3 秒刷新 · ' + (idle ? '当前无流量' : '实时速率')),
					h('a', {
						href: '/cgi-bin/luci/admin/vpn/tailscale-traffic',
						target: '_blank'
					}, '查看全部 →')
				])
			]);
		};
	}
});
