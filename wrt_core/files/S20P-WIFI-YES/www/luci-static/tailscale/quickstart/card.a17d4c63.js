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
	--ts-warn: #c88719;
	--ts-muted: rgba(127,127,127,.7);
	--ts-line: rgba(127,127,127,.18);
	--ts-soft: rgba(127,127,127,.055);
	container-type: inline-size;
	display: flex;
	flex-direction: column;
	gap: 9px;
	height: 100%;
	min-height: 0;
	color: inherit;
	font: 13px/1.4 system-ui, -apple-system, "Segoe UI", sans-serif;
}
.qs-ts-card * { box-sizing: border-box; }
.qs-ts-card header { display: flex; align-items: flex-start; justify-content: space-between; gap: 12px; }
.qs-ts-card h2 { margin: 0; font-size: 16px; line-height: 1.15; font-weight: 650; letter-spacing: -.015em; }
.qs-ts-card .sub { margin-top: 2px; color: var(--ts-muted); font-size: 10px; }
.qs-ts-card .pill { flex: none; display: inline-flex; align-items: center; gap: 6px; padding: 4px 9px; border: 1px solid var(--ts-line); border-radius: 999px; background: var(--ts-soft); color: var(--ts-muted); font-size: 11px; white-space: nowrap; }
.qs-ts-card .dot { flex: none; width: 7px; height: 7px; border-radius: 50%; background: var(--ts-good); box-shadow: 0 0 0 3px rgba(31,157,104,.12); }
.qs-ts-card .hero { position: relative; display: flex; align-items: center; gap: 0; padding: 8px 11px 10px; border: 1px solid var(--ts-line); border-radius: 10px; background: var(--ts-soft); overflow: hidden; }
.qs-ts-card .hero-online { display: flex; align-items: baseline; gap: 5px; min-width: 94px; padding-right: 14px; }
.qs-ts-card .hero-online strong { color: var(--ts-accent); font-size: 25px; line-height: 1; font-weight: 700; letter-spacing: -.03em; font-variant-numeric: tabular-nums; }
.qs-ts-card .hero-online span { color: var(--ts-muted); font-size: 10px; }
.qs-ts-card .hero-metric { display: flex; flex-direction: column; gap: 1px; min-width: 92px; padding: 0 14px; border-left: 1px solid var(--ts-line); }
.qs-ts-card .hero-metric span { color: var(--ts-muted); font-size: 9px; letter-spacing: .05em; text-transform: uppercase; }
.qs-ts-card .hero-metric strong { font-size: 13px; font-weight: 650; font-variant-numeric: tabular-nums; white-space: nowrap; }
.qs-ts-card .hero-metric.down strong { color: var(--ts-accent); }
.qs-ts-card .hero-metric.up strong { color: var(--ts-good); }
.qs-ts-card .hero-metric.idle strong { color: var(--ts-muted); font-weight: 500; }
.qs-ts-card .hero-state { margin-left: auto; display: flex; align-items: center; gap: 6px; padding-left: 12px; color: var(--ts-muted); font-size: 11px; white-space: nowrap; }
.qs-ts-card .hero-state i { display: block; width: 6px; height: 6px; border-radius: 50%; background: var(--ts-good); }
.qs-ts-card .hero-state.idle i { background: var(--ts-warn); }
.qs-ts-card .hero-bar { position: absolute; left: 0; right: 0; bottom: 0; height: 3px; background: rgba(127,127,127,.12); }
.qs-ts-card .hero-bar span { display: block; height: 100%; min-width: 3px; border-radius: 0 2px 2px 0; background: var(--ts-accent); }
.qs-ts-card .peers { display: grid; grid-template-columns: repeat(auto-fit, minmax(205px, 1fr)); grid-auto-rows: 82px; gap: 7px; min-height: 0; overflow: hidden; }
.qs-ts-card .peer { display: flex; flex-direction: column; justify-content: space-between; min-width: 0; height: 82px; padding: 9px 10px; border: 1px solid var(--ts-line); border-radius: 8px; background: var(--ts-soft); }
.qs-ts-card .peer-top { display: flex; align-items: center; gap: 6px; min-width: 0; }
.qs-ts-card .peer-top strong { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; font-size: 12px; font-weight: 600; }
.qs-ts-card .peer-top .path { margin-left: auto; flex: none; color: var(--ts-muted); font-size: 9px; }
.qs-ts-card .peer-top .path.direct { color: var(--ts-good); }
.qs-ts-card .peer-top .path.relay { color: var(--ts-warn); }
.qs-ts-card .peer-mid { display: flex; align-items: baseline; justify-content: space-between; gap: 8px; min-width: 0; }
.qs-ts-card .peer-ip { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; color: var(--ts-muted); font-size: 10px; }
.qs-ts-card .peer-rates { flex: none; display: flex; gap: 9px; font-size: 11px; font-variant-numeric: tabular-nums; white-space: nowrap; }
.qs-ts-card .peer-rates .down { color: var(--ts-accent); }
.qs-ts-card .peer-rates .up { color: var(--ts-good); }
.qs-ts-card .peer-rates .zero { color: var(--ts-muted); }
.qs-ts-card .empty { display: flex; align-items: center; justify-content: center; min-height: 74px; border: 1px dashed var(--ts-line); border-radius: 8px; color: var(--ts-muted); font-size: 12px; }
.qs-ts-card .insight { display: flex; align-items: center; gap: 13px; padding-top: 1px; color: var(--ts-muted); font-size: 10px; white-space: nowrap; }
.qs-ts-card .insight .item { display: inline-flex; align-items: center; gap: 4px; }
.qs-ts-card .insight .item i { width: 5px; height: 5px; border-radius: 50%; background: var(--ts-good); }
.qs-ts-card .insight .item.relay i { background: var(--ts-warn); }
.qs-ts-card .insight .item.idle i { background: rgba(127,127,127,.45); }
.qs-ts-card .insight .total { margin-left: auto; }
.qs-ts-card .pill.offline .dot { background: var(--ts-warn); box-shadow: 0 0 0 3px rgba(200,135,25,.12); }
.qs-ts-card footer { display: flex; align-items: center; justify-content: space-between; gap: 10px; margin-top: auto; color: var(--ts-muted); font-size: 10px; }
.qs-ts-card footer a { color: var(--ts-accent); text-decoration: none; white-space: nowrap; }
.qs-ts-card.summary { gap: 7px; }
.qs-ts-card.summary .hero { padding: 6px 9px 8px; }
.qs-ts-card.summary .hero-online strong { font-size: 21px; }
.qs-ts-card.summary .hero-metric { min-width: 74px; padding: 0 10px; }
.qs-ts-card.summary .hero-metric strong { font-size: 12px; }
.qs-ts-card.summary .peers { grid-auto-rows: 70px; }
.qs-ts-card.summary .peer { height: 70px; padding: 7px 9px; }
.qs-ts-card.summary .peers { max-width: 560px; }
@container (max-width: 560px) {
	.qs-ts-card .hero { flex-wrap: wrap; gap: 7px 0; }
	.qs-ts-card .hero-online { min-width: 82px; }
	.qs-ts-card .hero-metric { min-width: 78px; padding: 0 10px; }
	.qs-ts-card .hero-state { width: 100%; margin-left: 0; padding: 2px 0 0; border-top: 1px solid var(--ts-line); }
	.qs-ts-card .peers { grid-template-columns: 1fr; }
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

	return link.indexOf(':') >= 0 ? '直连' : ('中继 ' + link);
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
					domain: result.domain_name || '',
					status: result.status || 'unknown'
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
			const limit = context.form === 'summary' ? 2 : 6;
			const visiblePeers = onlinePeers.slice(0, limit);
			const hidden = Math.max(onlinePeers.length - visiblePeers.length, 0);
			const rxTotal = onlinePeers.reduce(function(sum, peer) { return sum + (peer.rxRate || 0); }, 0);
			const txTotal = onlinePeers.reduce(function(sum, peer) { return sum + (peer.txRate || 0); }, 0);
			const directCount = onlinePeers.filter(function(peer) { return (peer.link || '').indexOf(':') >= 0; }).length;
			const relayCount = onlinePeers.length - directCount;
			const idleCount = onlinePeers.filter(function(peer) { return (peer.rxRate || 0) + (peer.txRate || 0) <= 0; }).length;
			const cumulativeRx = onlinePeers.reduce(function(sum, peer) { return sum + (Number(peer.rx) || 0); }, 0);
			const cumulativeTx = onlinePeers.reduce(function(sum, peer) { return sum + (Number(peer.tx) || 0); }, 0);
			const idle = rxTotal + txTotal <= 0;
			const ratio = current.total ? Math.max(3, Math.round((current.online / current.total) * 100)) : 0;

			const hero = h('div', { class: 'hero' }, [
				h('div', { class: 'hero-online' }, [
					h('strong', {}, String(current.online || 0)),
					h('span', {}, '/ ' + (current.total || 0) + ' 在线')
				]),
				h('div', { class: 'hero-metric down' + (rxTotal > 0 ? '' : ' idle') }, [
					h('span', {}, '下载'),
					h('strong', {}, '↓ ' + formatRate(rxTotal))
				]),
				h('div', { class: 'hero-metric up' + (txTotal > 0 ? '' : ' idle') }, [
					h('span', {}, '上传'),
					h('strong', {}, '↑ ' + formatRate(txTotal))
				]),
				h('div', { class: 'hero-state' + (idle ? ' idle' : '') }, [
					h('i'),
					h('span', {}, idle ? '空闲' : '传输中')
				]),
				h('div', { class: 'hero-bar' }, [
					h('span', { style: 'width:' + ratio + '%' })
				])
			]);

			const peerNodes = visiblePeers.map(function(peer) {
				const idlePeer = (peer.rxRate || 0) + (peer.txRate || 0) <= 0;
				return h('div', { class: 'peer', title: peer.cumulative || '' }, [
					h('div', { class: 'peer-top' }, [
						h('span', { class: 'dot', style: 'width:6px;height:6px;box-shadow:none' }),
						h('strong', {}, peer.hostname || peer.ip || peer.id),
						h('span', { class: 'path ' + ((peer.link || '').indexOf(':') >= 0 ? 'direct' : 'relay') }, connectionText(peer))
					]),
					h('div', { class: 'peer-mid' }, [
						h('span', { class: 'peer-ip' }, peer.ip || ''),
						h('span', { class: 'peer-rates' }, [
							h('span', { class: idlePeer ? 'zero' : 'down' }, '↓' + formatRate(peer.rxRate)),
							h('span', { class: idlePeer ? 'zero' : 'up' }, '↑' + formatRate(peer.txRate))
						])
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
						h('h2', {}, 'Tailscale'),
						h('div', { class: 'sub' }, (current.ipv4 || '未获取地址') +
							(current.domain ? ' · ' + current.domain : ''))
					]),
					h('span', { class: 'pill' + (current.status === 'running' ? '' : ' offline') }, [
						h('span', { class: 'dot' }),
						current.status === 'running' ? '运行中' : '未连接'
					])
				]),
				hero,
				h('div', { class: 'peers' }, body),
				context.form === 'summary' ? null : h('div', { class: 'insight' }, [
					h('span', { class: 'item' }, [ h('i'), '直连 ' + directCount ]),
					h('span', { class: 'item relay' }, [ h('i'), '中继 ' + relayCount ]),
					h('span', { class: 'item idle' }, [ h('i'), '空闲 ' + idleCount ]),
					h('span', { class: 'total' }, '累计 ↓ ' + formatBytes(cumulativeRx) + ' · ↑ ' + formatBytes(cumulativeTx))
				]),
				h('footer', {}, [
					h('span', {}, '每 3 秒刷新 · ' + (hidden ? '还有 ' + hidden + ' 个节点' : (idle ? '当前无流量' : '实时速率'))),
					h('a', {
						href: '/cgi-bin/luci/admin/vpn/tailscale-traffic',
						target: '_blank'
					}, '查看全部 →')
				])
			]);
		};
	}
});
