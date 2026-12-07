import {
	defineComponent,
	h,
	ref,
	onMounted,
	onUnmounted
} from '/luci-static/quickstart/card-runtime-v1.js';

export const apiVersion = 1;

const CSS = `
.qs-reach-card {
	--reach-accent: var(--qs-card-accent, #553afe);
	--reach-ok: #1f9d68;
	--reach-ok-soft: rgba(31,157,104,.10);
	--reach-warn: #c88719;
	--reach-warn-soft: rgba(200,135,25,.12);
	--reach-fail: #c24141;
	--reach-fail-soft: rgba(194,65,65,.10);
	--reach-muted: rgba(127,127,127,.72);
	--reach-line: rgba(127,127,127,.17);
	--reach-soft: rgba(127,127,127,.05);
	container-type: inline-size;
	display: flex;
	flex-direction: column;
	gap: 9px;
	height: 100%;
	min-height: 0;
	padding: 12px 14px 10px;
	color: inherit;
	font: 13px/1.4 system-ui, -apple-system, "Segoe UI", sans-serif;
}
.qs-reach-card * { box-sizing: border-box; }
.qs-reach-card header { display: flex; align-items: flex-start; justify-content: space-between; gap: 12px; }
.qs-reach-card .brand { display: flex; align-items: center; gap: 9px; min-width: 0; }
.qs-reach-card .logo { flex: none; display: grid; place-items: center; width: 30px; height: 30px; border-radius: 9px; background: var(--reach-ok-soft); color: var(--reach-ok); }
.qs-reach-card .brand-copy { min-width: 0; }
.qs-reach-card h2 { margin: 0; font-size: 16px; line-height: 1.15; font-weight: 650; letter-spacing: -.015em; }
.qs-reach-card .sub { margin-top: 2px; color: var(--reach-muted); font-size: 10px; }
.qs-reach-card .pill { flex: none; display: inline-flex; align-items: center; gap: 6px; padding: 4px 9px; border: 1px solid var(--reach-line); border-radius: 999px; background: var(--reach-soft); color: var(--reach-muted); font-size: 11px; white-space: nowrap; }
.qs-reach-card .pill .dot { width: 7px; height: 7px; border-radius: 50%; background: var(--reach-ok); box-shadow: 0 0 0 3px var(--reach-ok-soft); }
.qs-reach-card .pill.warn .dot { background: var(--reach-warn); box-shadow: 0 0 0 3px var(--reach-warn-soft); }
.qs-reach-card .pill.fail .dot { background: var(--reach-fail); box-shadow: 0 0 0 3px var(--reach-fail-soft); }
.qs-reach-card .summary { display: flex; flex-direction: column; gap: 6px; padding: 8px 10px; border: 1px solid var(--reach-line); border-radius: 9px; background: var(--reach-soft); }
.qs-reach-card .summary-top { display: flex; align-items: baseline; justify-content: space-between; gap: 10px; }
.qs-reach-card .counts { display: flex; align-items: baseline; gap: 6px; white-space: nowrap; }
.qs-reach-card .counts strong { color: var(--reach-ok); font-size: 21px; line-height: 1; font-weight: 700; font-variant-numeric: tabular-nums; }
.qs-reach-card .counts span { color: var(--reach-muted); font-size: 10px; }
.qs-reach-card .meta { color: var(--reach-muted); font-size: 9px; white-space: nowrap; }
.qs-reach-card .bar { display: flex; height: 4px; overflow: hidden; border-radius: 999px; background: rgba(127,127,127,.12); }
.qs-reach-card .bar .ok { background: var(--reach-ok); }
.qs-reach-card .bar .warn { background: var(--reach-warn); }
.qs-reach-card .bar .fail { background: var(--reach-fail); }
.qs-reach-card .sites { display: grid; grid-template-columns: repeat(auto-fit, minmax(110px, 145px)); justify-content: center; grid-auto-rows: 58px; gap: 7px; min-height: 0; overflow: hidden; }
.qs-reach-card .site { --site: var(--reach-ok); --site-soft: var(--reach-ok-soft); display: flex; align-items: center; gap: 7px; min-width: 0; height: 58px; padding: 7px 8px; border: 1px solid var(--reach-line); border-radius: 8px; background: var(--site-soft); }
.qs-reach-card .site.warn { --site: var(--reach-warn); --site-soft: var(--reach-warn-soft); }
.qs-reach-card .site.fail { --site: var(--reach-fail); --site-soft: var(--reach-fail-soft); }
.qs-reach-card .badge { flex: none; display: grid; place-items: center; width: 26px; height: 26px; border-radius: 7px; background: var(--site); color: #fff; font-size: 10px; font-weight: 700; letter-spacing: -.02em; }
.qs-reach-card .site-copy { display: flex; flex-direction: column; gap: 1px; min-width: 0; }
.qs-reach-card .site-copy strong { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; font-size: 11px; font-weight: 600; }
.qs-reach-card .site-copy span { color: var(--reach-muted); font-size: 9px; font-variant-numeric: tabular-nums; }
.qs-reach-card .state { margin-left: auto; flex: none; color: var(--site); font-size: 9px; }
.qs-reach-card .empty { display: flex; align-items: center; justify-content: center; min-height: 64px; border: 1px dashed var(--reach-line); border-radius: 8px; color: var(--reach-muted); font-size: 12px; }
.qs-reach-card footer { display: flex; align-items: center; justify-content: space-between; gap: 10px; margin-top: auto; color: var(--reach-muted); font-size: 10px; }
.qs-reach-card footer .legend { display: flex; gap: 10px; }
.qs-reach-card footer .legend i { display: inline-block; width: 5px; height: 5px; margin-right: 3px; border-radius: 50%; background: var(--reach-ok); }
.qs-reach-card footer .legend .warn i { background: var(--reach-warn); }
.qs-reach-card footer .legend .fail i { background: var(--reach-fail); }
.qs-reach-card.summary { gap: 6px; padding: 8px 10px; }
.qs-reach-card.summary .logo { width: 26px; height: 26px; }
.qs-reach-card.summary h2 { font-size: 15px; }
.qs-reach-card.summary .summary { padding: 6px 8px; }
.qs-reach-card.summary .counts strong { font-size: 18px; }
.qs-reach-card.summary .sites { grid-auto-rows: 50px; grid-template-columns: repeat(2, minmax(0, 1fr)); max-width: 360px; }
.qs-reach-card.summary .site { height: 50px; padding: 6px 7px; }
.qs-reach-card.summary .site:nth-child(n+5) { display: none; }
@container (max-width: 560px) {
	.qs-reach-card .sites { grid-template-columns: repeat(2, minmax(0, 1fr)); }
}
`;

function formatLatency(value) {
	const ms = Number(value) || 0;
	return ms > 0 ? ms + ' ms' : '超时';
}

function statusText(status) {
	if (status === 'ok') return '可达';
	if (status === 'warn') return '受限';
	return '不可达';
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
		const data = ref({ checkedAt: 0, sites: [] });
		let timer = null;

		async function load() {
			try {
				const result = await context.request('/summary');
				data.value = {
					checkedAt: Number(result.checkedAt) || 0,
					sites: Array.isArray(result.sites) ? result.sites : []
				};
			} catch (e) {
				// Keep the last good result while the probe is restarting.
			}
		}

		onMounted(function() {
			load();
			timer = setInterval(load, 5000);
		});

		onUnmounted(function() {
			if (timer)
				clearInterval(timer);
		});

		return function() {
			const sites = data.value.sites || [];
			const checkedAt = data.value.checkedAt || 0;
			const age = checkedAt ? Math.max(0, Math.floor(Date.now() / 1000) - checkedAt) : 0;
			const stale = !sites.length || age > 90;
			const okCount = sites.filter(function(site) { return site.status === 'ok'; }).length;
			const warnCount = sites.filter(function(site) { return site.status === 'warn'; }).length;
			const failCount = sites.filter(function(site) { return site.status === 'fail'; }).length;
			const total = sites.length;
			const latencies = sites.filter(function(site) { return site.status !== 'fail' && site.latency > 0; }).map(function(site) { return site.latency; });
			const avgLatency = latencies.length ? Math.round(latencies.reduce(function(sum, value) { return sum + value; }, 0) / latencies.length) : 0;
			const lastCheck = checkedAt ? new Date(checkedAt * 1000).toLocaleTimeString() : '—';
			const bar = function(cls, count) {
				return count ? h('span', { class: cls, style: 'width:' + (count / total * 100).toFixed(1) + '%' }) : null;
			};

			const header = h('header', {}, [
				h('div', { class: 'brand' }, [
					h('span', { class: 'logo' }, [
						h('svg', { viewBox: '0 0 24 24', width: '17', height: '17', fill: 'none', stroke: 'currentColor', 'stroke-width': '1.8', 'stroke-linecap': 'round' }, [
							h('circle', { cx: '12', cy: '12', r: '8.5' }),
							h('path', { d: 'M3.8 12h16.4M12 3.5c2.4 2.4 3.6 5.2 3.6 8.5S14.4 18.1 12 20.5M12 3.5C9.6 5.9 8.4 8.7 8.4 12s1.2 6.1 3.6 8.5' })
						])
					]),
					h('div', { class: 'brand-copy' }, [
						h('h2', {}, '网络可达性'),
						h('div', { class: 'sub' }, '当前网络 · 10 个代表性站点')
					])
				]),
				h('span', { class: 'pill' + (stale ? ' warn' : (failCount ? ' fail' : '')) }, [
					h('span', { class: 'dot' }),
					stale ? '检测中' : (okCount + '/' + total + ' 可达')
				])
			]);

			const summary = h('div', { class: 'summary' }, [
				h('div', { class: 'summary-top' }, [
					h('div', { class: 'counts' }, [
						h('strong', {}, String(okCount)),
						h('span', {}, '/ ' + total + ' 可达')
					]),
					h('div', { class: 'meta' }, (avgLatency ? '平均 ' + avgLatency + ' ms · ' : '') + '检测于 ' + lastCheck)
				]),
				h('div', { class: 'bar' }, [
					bar('ok', okCount),
					bar('warn', warnCount),
					bar('fail', failCount)
				])
			]);

			const nodes = sites.map(function(site) {
				const status = site.status === 'ok' ? 'ok' : (site.status === 'warn' ? 'warn' : 'fail');
				return h('div', {
					class: 'site ' + status,
					title: site.name + ' · HTTP ' + (site.code || '000') + ' · ' + formatLatency(site.latency)
				}, [
					h('span', { class: 'badge' }, site.short || site.name.charAt(0)),
					h('div', { class: 'site-copy' }, [
						h('strong', {}, site.name),
						h('span', {}, formatLatency(site.latency))
					]),
					h('span', { class: 'state' }, statusText(site.status))
				]);
			});

			const body = nodes.length ? nodes : [
				h('div', { class: 'empty' }, stale ? '正在检测站点可达性…' : '暂无结果')
			];

			return h('div', { class: 'qs-reach-card' + (context.form === 'summary' ? ' summary' : '') }, [
				h('style', CSS),
				header,
				summary,
				h('div', { class: 'sites' }, body),
				h('footer', {}, [
					h('span', {}, stale ? '首次检测约需几秒 · 每 60 秒更新' : '每 60 秒自动检测 · HTTP 响应即视为可达'),
					h('span', { class: 'legend' }, [
						h('span', {}, [ h('i'), '可达' ]),
						h('span', { class: 'warn' }, [ h('i'), '受限' ]),
						h('span', { class: 'fail' }, [ h('i'), '不可达' ])
					])
				])
			]);
		};
	}
});
