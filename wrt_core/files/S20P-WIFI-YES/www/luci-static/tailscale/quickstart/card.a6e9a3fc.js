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
	--ts-accent-soft: rgba(85,58,254,.10);
	--ts-good: #1f9d68;
	--ts-good-soft: rgba(31,157,104,.10);
	--ts-warn: #c88719;
	--ts-warn-soft: rgba(200,135,25,.12);
	--ts-muted: rgba(127,127,127,.72);
	--ts-line: rgba(127,127,127,.17);
	--ts-soft: rgba(127,127,127,.05);
	container-type: inline-size;
	display: grid;
	grid-template-columns: 48px minmax(0, 1fr);
	column-gap: 12px;
	height: 100%;
	min-height: 0;
	padding: 12px 14px 10px;
	color: inherit;
	font: 13px/1.4 system-ui, -apple-system, "Segoe UI", sans-serif;
}
.qs-ts-card * { box-sizing: border-box; }
.qs-ts-card .rail { display: flex; flex-direction: column; align-items: center; gap: 8px; min-height: 0; padding-right: 10px; border-right: 1px solid var(--ts-line); }
.qs-ts-card .logo { flex: none; display: grid; place-items: center; width: 30px; height: 30px; border-radius: 9px; background: var(--ts-accent-soft); color: var(--ts-accent); }
.qs-ts-card .vertical { writing-mode: vertical-rl; transform: rotate(180deg); color: var(--ts-muted); font-size: 8px; letter-spacing: .2em; white-space: nowrap; }
.qs-ts-card .rail-bottom { display: flex; flex-direction: column; align-items: center; gap: 4px; margin-top: auto; }
.qs-ts-card .rail-live-dot { width: 6px; height: 6px; border-radius: 50%; background: var(--ts-good); box-shadow: 0 0 0 3px var(--ts-good-soft); }
.qs-ts-card .rail-label { color: var(--ts-muted); font-size: 8px; letter-spacing: .08em; }
.qs-ts-card .content { display: flex; flex-direction: column; gap: 8px; min-width: 0; min-height: 0; }
.qs-ts-card .ts-header { display: flex; align-items: flex-start; justify-content: space-between; gap: 12px; }
.qs-ts-card h2 { margin: 0; font-size: 16px; line-height: 1.15; font-weight: 650; letter-spacing: -.015em; }
.qs-ts-card .sub { margin-top: 2px; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; color: var(--ts-muted); font-size: 10px; }
.qs-ts-card .pill { flex: none; display: inline-flex; align-items: center; gap: 6px; padding: 4px 9px; border: 1px solid var(--ts-line); border-radius: 999px; background: var(--ts-soft); color: var(--ts-muted); font-size: 11px; white-space: nowrap; }
.qs-ts-card .dot { flex: none; width: 7px; height: 7px; border-radius: 50%; background: var(--ts-good); box-shadow: 0 0 0 3px var(--ts-good-soft); }
.qs-ts-card .pill.offline .dot { background: var(--ts-warn); box-shadow: 0 0 0 3px var(--ts-warn-soft); }
.qs-ts-card .hero { position: relative; display: grid; grid-template-columns: 300px minmax(0, 1fr); align-items: stretch; gap: 0; padding: 9px 11px 11px; border: 1px solid var(--ts-line); border-radius: 10px; background: var(--ts-soft); overflow: hidden; }
.qs-ts-card .hero-left { display: flex; align-items: center; min-width: 0; }
.qs-ts-card .hero-online { display: flex; align-items: baseline; gap: 6px; min-width: 92px; padding-right: 14px; }
.qs-ts-card .hero-online strong { color: var(--ts-accent); font-size: 25px; line-height: 1; font-weight: 700; font-variant-numeric: tabular-nums; }
.qs-ts-card .hero-online span { color: var(--ts-muted); font-size: 10px; }
.qs-ts-card .hero-metric { display: flex; flex-direction: column; gap: 1px; min-width: 92px; padding: 0 14px; border-left: 1px solid var(--ts-line); }
.qs-ts-card .hero-metric span { color: var(--ts-muted); font-size: 9px; letter-spacing: .05em; text-transform: uppercase; }
.qs-ts-card .hero-metric strong { font-size: 13px; font-weight: 650; font-variant-numeric: tabular-nums; white-space: nowrap; }
.qs-ts-card .hero-metric.down strong { color: var(--ts-accent); }
.qs-ts-card .hero-metric.up strong { color: var(--ts-good); }
.qs-ts-card .hero-metric.idle strong { color: var(--ts-muted); font-weight: 500; }
.qs-ts-card .spark { display: flex; flex-direction: column; gap: 2px; min-width: 0; padding-left: 14px; border-left: 1px solid var(--ts-line); }
.qs-ts-card .spark-head { display: flex; align-items: center; justify-content: space-between; gap: 8px; color: var(--ts-muted); font-size: 9px; letter-spacing: .04em; text-transform: uppercase; }
.qs-ts-card .spark-window { text-transform: none; letter-spacing: 0; }
.qs-ts-card .spark svg { display: block; width: 100%; height: 30px; overflow: visible; }
.qs-ts-card .spark-axis { display: flex; justify-content: space-between; color: var(--ts-muted); font-size: 8px; }
.qs-ts-card .spark-legend { display: flex; align-items: center; gap: 10px; color: var(--ts-muted); font-size: 9px; }
.qs-ts-card .spark-legend .down { color: var(--ts-accent); }
.qs-ts-card .spark-legend .up { color: var(--ts-good); }
.qs-ts-card .spark-peak { margin-left: auto; }
.qs-ts-card .spark-state { display: flex; align-items: center; gap: 5px; margin-left: 8px; }
.qs-ts-card .spark-state i { display: block; width: 5px; height: 5px; border-radius: 50%; background: var(--ts-good); }
.qs-ts-card .spark-state.idle i { background: var(--ts-warn); }
.qs-ts-card .peers { display: grid; grid-template-columns: repeat(auto-fit, minmax(135px, 175px)); justify-content: center; grid-auto-rows: 104px; gap: 7px; min-height: 0; overflow: hidden; }
.qs-ts-card .peer { display: flex; flex-direction: column; justify-content: flex-start; gap: 2px; min-width: 0; height: 104px; padding: 8px 9px; border: 1px solid var(--ts-line); border-radius: 8px; background: var(--ts-soft); }
.qs-ts-card .peer.offline { opacity: .58; }
.qs-ts-card .peer.self { border-color: var(--ts-accent); background: var(--ts-accent-soft); }
.qs-ts-card .peer-top { display: flex; align-items: center; gap: 6px; min-width: 0; }
.qs-ts-card .peer-top strong { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; font-size: 12px; font-weight: 600; }
.qs-ts-card .peer-top .path { margin-left: auto; flex: none; color: var(--ts-muted); font-size: 9px; }
.qs-ts-card .peer-top .path.direct { color: var(--ts-good); }
.qs-ts-card .peer-top .path.relay { color: var(--ts-warn); }
.qs-ts-card .peer-ip { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; color: var(--ts-muted); font-size: 10px; }
.qs-ts-card .peer-spark { height: 20px; margin: 2px 0 1px; }
.qs-ts-card .peer-spark svg { display: block; width: 100%; height: 20px; overflow: visible; }
.qs-ts-card .peer-rates { display: flex; gap: 8px; margin-top: auto; font-size: 11px; font-variant-numeric: tabular-nums; white-space: nowrap; }
.qs-ts-card .peer-rates .down { color: var(--ts-accent); }
.qs-ts-card .peer-rates .up { color: var(--ts-good); }
.qs-ts-card .peer-rates .zero { color: var(--ts-muted); }
.qs-ts-card .empty { display: flex; align-items: center; justify-content: center; min-height: 74px; border: 1px dashed var(--ts-line); border-radius: 8px; color: var(--ts-muted); font-size: 12px; }
.qs-ts-card .insight { display: flex; align-items: center; gap: 13px; padding-top: 1px; color: var(--ts-muted); font-size: 10px; white-space: nowrap; }
.qs-ts-card .insight .item { display: inline-flex; align-items: center; gap: 4px; }
.qs-ts-card .insight .item i { width: 5px; height: 5px; border-radius: 50%; background: var(--ts-good); }
.qs-ts-card .insight .item.relay i { background: var(--ts-warn); }
.qs-ts-card .insight .item.offline i { background: rgba(127,127,127,.4); }
.qs-ts-card .insight .total { margin-left: auto; }
.qs-ts-card .ts-footer { display: flex; align-items: center; justify-content: space-between; gap: 10px; margin-top: auto; color: var(--ts-muted); font-size: 10px; }
.qs-ts-card .ts-footer a { color: var(--ts-accent); text-decoration: none; white-space: nowrap; }
.qs-ts-card.summary { grid-template-columns: minmax(0, 1fr); padding: 8px 10px; gap: 6px; }
.qs-ts-card.summary .rail { display: none; }
.qs-ts-card.summary .hero { grid-template-columns: minmax(0, 1fr); padding: 7px 9px 9px; }
.qs-ts-card.summary .hero-metric { min-width: 74px; padding: 0 10px; }
.qs-ts-card.summary .hero-metric strong { font-size: 12px; }
.qs-ts-card.summary .spark { display: none; }
.qs-ts-card.summary .peers { grid-auto-rows: 72px; max-width: 420px; }
.qs-ts-card.summary .peer { height: 72px; padding: 7px 9px; }
.qs-ts-card.summary .peer-spark { display: none; }
.qs-ts-card.summary .insight { display: none; }
@container (max-width: 760px) {
	.qs-ts-card .hero { grid-template-columns: minmax(0, 1fr); }
	.qs-ts-card .spark { display: none; }
}
@container (max-width: 700px) {
	.qs-ts-card { grid-template-columns: minmax(0, 1fr); padding: 10px; }
	.qs-ts-card .rail { display: none; }
}
@container (max-width: 560px) {
	.qs-ts-card .hero-left { flex-wrap: wrap; gap: 6px 0; }
	.qs-ts-card .hero-online { min-width: 96px; }
	.qs-ts-card .hero-metric { min-width: 78px; padding: 0 10px; }
	.qs-ts-card .peers { grid-template-columns: repeat(2, minmax(0, 1fr)); }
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

	return link.indexOf(':') >= 0 ? '直连' : '中继';
}

function sparkline(history, key, color, height) {
	const values = history.length ? history : [{ rx: 0, tx: 0 }, { rx: 0, tx: 0 }];
	const max = Math.max.apply(null, values.map(function(item) { return item[key] || 0; }).concat([ 1 ]));
	const last = Math.max(values.length - 1, 1);
	const hgt = height || 32;
	const top = 2;
	const bottom = hgt - 2;
	const points = values.map(function(item, index) {
		const x = (index / last) * 120;
		const y = bottom - ((item[key] || 0) / max) * (bottom - top);
		return x.toFixed(1) + ',' + y.toFixed(1);
	}).join(' ');

	return h('polyline', {
		points: points,
		fill: 'none',
		stroke: color,
		'stroke-width': 1.6,
		'stroke-linecap': 'round',
		'stroke-linejoin': 'round'
	});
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
		const data = ref({ peers: [], online: 0, total: 0, ipv4: '', history: [], peerHistory: {}, self: {}, selfHistory: [] });
		const previous = {};
		const sparkWidth = ref(360);
		const sparkEl = ref(null);
		let previousAt = Date.now();
		let timer = null;
		let observer = null;

		async function load() {
			try {
				const result = await context.request('/summary');
				const peers = Array.isArray(result.peers) ? result.peers : [];
				const now = Date.now();
				const elapsed = Math.max((now - previousAt) / 1000, 0.001);
				const history = (data.value.history || []).slice();
				const peerHistory = data.value.peerHistory || {};
				let rxTotal = 0;
				let txTotal = 0;

				for (const peer of peers) {
					const old = previous[peer.id] || {};
					const rx = Number(peer.rx) || 0;
					const tx = Number(peer.tx) || 0;

					peer.rxRate = old.rx === undefined ? 0 : Math.max((rx - old.rx) / elapsed, 0);
					peer.txRate = old.tx === undefined ? 0 : Math.max((tx - old.tx) / elapsed, 0);
					peer.cumulative = formatBytes(rx) + ' ↓ / ' + formatBytes(tx) + ' ↑';
					previous[peer.id] = { rx: rx, tx: tx };

					const samples = peerHistory[peer.id] || (peerHistory[peer.id] = []);
					samples.push({ rx: peer.rxRate, tx: peer.txRate });
					while (samples.length > 60)
						samples.shift();
					peer.history = samples;
					peer.peak = samples.reduce(function(max, sample) {
						return Math.max(max, sample.rx || 0, sample.tx || 0);
					}, 0);

					if (peer.online) {
						rxTotal += peer.rxRate;
						txTotal += peer.txRate;
					}
				}

				const selfInfo = result.self || {};
				const selfRx = Number(selfInfo.rx) || 0;
				const selfTx = Number(selfInfo.tx) || 0;
				const oldSelf = previous.__self || {};
				const selfRxRate = oldSelf.rx === undefined ? 0 : Math.max((selfRx - oldSelf.rx) / elapsed, 0);
				const selfTxRate = oldSelf.tx === undefined ? 0 : Math.max((selfTx - oldSelf.tx) / elapsed, 0);
				previous.__self = { rx: selfRx, tx: selfTx };
				const selfHistory = (data.value.selfHistory || []).slice();
				selfHistory.push({ rx: selfRxRate, tx: selfTxRate });
				while (selfHistory.length > 60)
					selfHistory.shift();

				history.push({ rx: rxTotal, tx: txTotal });
				while (history.length > 600)
					history.shift();

				previousAt = now;
				data.value = {
					peers: peers,
					online: result.online || 0,
					total: result.total || peers.length,
					ipv4: result.ipv4 || '',
					domain: result.domain_name || '',
					status: result.status || 'unknown',
					history: history,
					peerHistory: peerHistory,
					self: {
						hostname: selfInfo.hostname || '',
						ipv4: selfInfo.ipv4 || result.ipv4 || '',
						rx: selfRx,
						tx: selfTx,
						rxRate: selfRxRate,
						txRate: selfTxRate,
						history: selfHistory
					},
					selfHistory: selfHistory
				};
			} catch (e) {
				// Keep the last good snapshot while the service is restarting.
			}
		}

		onMounted(function() {
			load();
			timer = setInterval(load, 3000);
			if (sparkEl.value && typeof ResizeObserver !== 'undefined') {
				observer = new ResizeObserver(function(entries) {
					if (entries[0] && entries[0].contentRect.width)
						sparkWidth.value = entries[0].contentRect.width;
				});
				observer.observe(sparkEl.value);
			}
		});

		onUnmounted(function() {
			if (timer)
				clearInterval(timer);
			if (observer)
				observer.disconnect();
		});

		return function() {
			const current = data.value || {};
			const self = current.self || {};
			const selfRxRate = Number(self.rxRate) || 0;
			const selfTxRate = Number(self.txRate) || 0;
			const selfHistory = self.history || current.selfHistory || [];
			const selfIdle = selfRxRate + selfTxRate <= 0;
			const allPeers = current.peers || [];
			const onlinePeers = allPeers.filter(function(peer) { return peer.online; }).sort(function(a, b) { return (b.peak || 0) - (a.peak || 0); });
			const sortedPeers = allPeers.slice().sort(function(a, b) {
				if (a.online !== b.online)
					return a.online ? -1 : 1;
				return (b.peak || 0) - (a.peak || 0) || (b.rxRate + b.txRate) - (a.rxRate + a.txRate);
			});
			const visiblePeers = context.form === 'summary'
				? onlinePeers.slice(0, 2)
				: sortedPeers.slice(0, 8);
			const hidden = Math.max(sortedPeers.length - visiblePeers.length, 0);
			const rxTotal = onlinePeers.reduce(function(sum, peer) { return sum + (peer.rxRate || 0); }, 0);
			const txTotal = onlinePeers.reduce(function(sum, peer) { return sum + (peer.txRate || 0); }, 0);
			const directCount = onlinePeers.filter(function(peer) { return (peer.link || '').indexOf(':') >= 0; }).length;
			const relayCount = onlinePeers.length - directCount;
			const offlineCount = allPeers.length - onlinePeers.length;
			const idleCount = onlinePeers.filter(function(peer) { return (peer.rxRate || 0) + (peer.txRate || 0) <= 0; }).length;
			const cumulativeRx = onlinePeers.reduce(function(sum, peer) { return sum + (Number(peer.rx) || 0); }, 0);
			const cumulativeTx = onlinePeers.reduce(function(sum, peer) { return sum + (Number(peer.tx) || 0); }, 0);
			const idle = selfIdle;
			const history = selfHistory;
			const chartWidth = sparkWidth.value || 360;
			const targetSamples = chartWidth <= 400
				? 40
				: chartWidth >= 1100
					? 600
					: Math.round(40 + ((chartWidth - 400) / 700) * 560);
			const sampleCount = Math.max(2, Math.min(history.length || 2, targetSamples));
			const visibleHistory = history.slice(-sampleCount);
			const windowSeconds = Math.max(3, (sampleCount - 1) * 3);
			const peakRate = visibleHistory.reduce(function(max, sample) { return Math.max(max, sample.rx || 0, sample.tx || 0); }, 0);
			const windowLabel = windowSeconds >= 60
				? (windowSeconds / 60).toFixed(1).replace(/\.0$/, '') + ' 分钟'
				: windowSeconds + ' 秒';

			const rail = h('aside', { class: 'rail' }, [
				h('span', { class: 'logo' }, [
					h('svg', { viewBox: '0 0 24 24', width: '17', height: '17', fill: 'none', stroke: 'currentColor', 'stroke-width': '1.8', 'stroke-linecap': 'round' }, [
						h('circle', { cx: '12', cy: '5', r: '2.5' }),
						h('circle', { cx: '5', cy: '18', r: '2.5' }),
						h('circle', { cx: '19', cy: '18', r: '2.5' }),
						h('path', { d: 'M10.8 7.2 6.4 15.6M13.2 7.2l4.4 8.4M7.5 18h9' })
					])
				]),
				h('span', { class: 'vertical' }, 'MESH VPN'),
				h('div', { class: 'rail-bottom' }, [
					h('span', { class: 'rail-live-dot' }),
					h('span', { class: 'rail-label' }, current.status === 'running' ? 'LIVE' : 'OFF')
				])
			]);

			const header = h('header', { class: 'ts-header' }, [
				h('div', { class: 'brand-copy' }, [
					h('h2', {}, 'Tailscale'),
					h('div', { class: 'sub' }, (current.ipv4 || '未获取地址') + (current.domain ? ' · ' + current.domain : ''))
				]),
				h('span', { class: 'pill' + (current.status === 'running' ? '' : ' offline') }, [
					h('span', { class: 'dot' }),
					current.status === 'running' ? '运行中' : '未连接'
				])
			]);

			const hero = h('div', { class: 'hero' }, [
				h('div', { class: 'hero-left' }, [
					h('div', { class: 'hero-online' }, [
						h('strong', {}, String(current.online || 0)),
						h('span', {}, '/ ' + (current.total || 0) + ' 在线')
					]),
					h('div', { class: 'hero-metric down' + (selfRxRate > 0 ? '' : ' idle') }, [
						h('span', {}, '本机 ↓'),
						h('strong', {}, '↓ ' + formatRate(selfRxRate))
					]),
					h('div', { class: 'hero-metric up' + (selfTxRate > 0 ? '' : ' idle') }, [
						h('span', {}, '本机 ↑'),
						h('strong', {}, '↑ ' + formatRate(selfTxRate))
					])
				]),
				h('div', { class: 'spark', ref: function(el) { sparkEl.value = el; if (el && observer) observer.observe(el); } }, [
					h('div', { class: 'spark-head' }, [
						h('span', {}, '本机吞吐趋势'),
						h('span', { class: 'spark-window' }, '最近 ' + windowLabel)
					]),
					h('svg', { viewBox: '0 0 120 32', preserveAspectRatio: 'none' }, [
						h('line', { x1: '0', y1: '16', x2: '120', y2: '16', stroke: 'rgba(127,127,127,.16)', 'stroke-width': '0.6', 'stroke-dasharray': '2 3' }),
						sparkline(visibleHistory, 'rx', 'var(--ts-accent)'),
						sparkline(visibleHistory, 'tx', 'var(--ts-good)')
					]),
					h('div', { class: 'spark-axis' }, [
						h('span', {}, '−' + windowLabel),
						h('span', {}, '现在')
					]),
					h('div', { class: 'spark-legend' }, [
						h('span', { class: 'down' }, '↓ 下载'),
						h('span', { class: 'up' }, '↑ 上传'),
						h('span', { class: 'spark-peak' }, '峰值 ' + formatRate(peakRate)),
						h('span', { class: 'spark-state' + (idle ? ' idle' : '') }, [
							h('i'),
							h('span', {}, idle ? '空闲' : '传输中')
						])
					])
				])
			]);

			const peerNodes = visiblePeers.map(function(peer) {
				const idlePeer = !peer.online || (peer.rxRate || 0) + (peer.txRate || 0) <= 0;
				return h('div', { class: 'peer' + (peer.online ? '' : ' offline'), title: peer.cumulative || '' }, [
					h('div', { class: 'peer-top' }, [
						h('span', { class: 'dot', style: 'width:6px;height:6px;box-shadow:none;background:' + (peer.online ? 'var(--ts-good)' : 'rgba(127,127,127,.45)') }),
						h('strong', {}, peer.hostname || peer.ip || peer.id),
						h('span', { class: 'path ' + ((peer.link || '').indexOf(':') >= 0 ? 'direct' : 'relay') }, connectionText(peer))
					]),
					h('div', { class: 'peer-ip' }, peer.ip || ''),
					peer.online
						? h('div', { class: 'peer-spark' }, [
							h('svg', { viewBox: '0 0 120 24', preserveAspectRatio: 'none' }, [
								sparkline(peer.history || [], 'rx', 'var(--ts-accent)', 24),
								sparkline(peer.history || [], 'tx', 'var(--ts-good)', 24)
							])
						])
						: null,
					peer.online
						? h('div', { class: 'peer-rates' }, [
							h('span', { class: idlePeer ? 'zero' : 'down' }, '↓' + formatRate(peer.rxRate)),
							h('span', { class: idlePeer ? 'zero' : 'up' }, '↑' + formatRate(peer.txRate))
						])
						: h('div', { class: 'peer-rates' }, [ h('span', { class: 'zero' }, '离线') ])
				]);
			});

			const selfNode = h('div', { class: 'peer self' }, [
				h('div', { class: 'peer-top' }, [
					h('span', { class: 'dot', style: 'width:6px;height:6px;box-shadow:none;background:var(--ts-good)' }),
					h('strong', {}, self.hostname || '本机'),
					h('span', { class: 'path direct' }, '本机')
				]),
				h('div', { class: 'peer-ip' }, self.ipv4 || current.ipv4 || ''),
				h('div', { class: 'peer-spark' }, [
					h('svg', { viewBox: '0 0 120 24', preserveAspectRatio: 'none' }, [
						sparkline(selfHistory, 'rx', 'var(--ts-accent)', 24),
						sparkline(selfHistory, 'tx', 'var(--ts-good)', 24)
					])
				]),
				h('div', { class: 'peer-rates' }, [
					h('span', { class: selfIdle ? 'zero' : 'down' }, '↓' + formatRate(selfRxRate)),
					h('span', { class: selfIdle ? 'zero' : 'up' }, '↑' + formatRate(selfTxRate))
				])
			]);
			const selfNodes = context.form === 'summary' ? [] : [selfNode];
			const body = selfNodes.concat(peerNodes.length ? peerNodes : [
				h('div', { class: 'empty' }, '暂无节点')
			]);

			const insight = context.form === 'summary' ? null : h('div', { class: 'insight' }, [
				h('span', { class: 'item' }, [ h('i'), '直连 ' + directCount ]),
				h('span', { class: 'item relay' }, [ h('i'), '中继 ' + relayCount ]),
				h('span', { class: 'item offline' }, [ h('i'), '离线 ' + offlineCount ]),
				h('span', { class: 'item' }, [ h('i'), '空闲 ' + idleCount ]),
				h('span', { class: 'total' }, '累计 ↓ ' + formatBytes(cumulativeRx) + ' · ↑ ' + formatBytes(cumulativeTx))
			]);

			const footer = h('footer', { class: 'ts-footer' }, [
				h('span', {}, '每 3 秒刷新 · ' + (hidden ? '还有 ' + hidden + ' 个节点' : (idle ? '当前无流量' : '实时速率'))),
				h('a', { href: '/cgi-bin/luci/admin/vpn/tailscale-traffic', target: '_blank' }, '查看全部 →')
			]);

			return h('div', { class: 'qs-ts-card' + (context.form === 'summary' ? ' summary' : '') }, [
				h('style', CSS),
				rail,
				h('div', { class: 'content' }, [
					header,
					hero,
					h('div', { class: 'peers' }, body),
					insight,
					footer
				])
			]);
		};
	}
});
