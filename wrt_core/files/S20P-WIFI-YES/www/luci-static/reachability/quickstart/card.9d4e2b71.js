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
	position: relative;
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
.qs-reach-card .conns { display: flex; flex-direction: column; gap: 6px; padding: 8px 10px; border: 1px solid var(--reach-line); border-radius: 9px; background: var(--reach-soft); }
.qs-reach-card .conns-top { display: flex; align-items: baseline; justify-content: space-between; gap: 10px; }
.qs-reach-card .conns-title { font-size: 12px; font-weight: 600; }
.qs-reach-card .conns-total { color: var(--reach-muted); font-size: 10px; white-space: nowrap; font-variant-numeric: tabular-nums; }
.qs-reach-card .conns-total strong { color: inherit; font-size: 15px; line-height: 1; }
.qs-reach-card .conns-stats { display: grid; grid-template-columns: repeat(3, 1fr); gap: 6px; }
.qs-reach-card .conns-stat { display: flex; flex-direction: column; align-items: center; gap: 1px; padding: 5px 2px; border-radius: 7px; background: rgba(127,127,127,.07); }
.qs-reach-card .conns-stat span { font-size: 9px; color: var(--reach-muted); }
.qs-reach-card .conns-stat strong { font-size: 14px; line-height: 1.1; font-variant-numeric: tabular-nums; }
.qs-reach-card .conns-list { display: flex; flex-direction: column; gap: 3px; }
.qs-reach-card .conns-row { display: flex; align-items: center; gap: 8px; font-variant-numeric: tabular-nums; }
.qs-reach-card .conns-row .ip { flex: none; min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; font-family: ui-monospace, SFMono-Regular, Menlo, monospace; font-size: 11px; }
.qs-reach-card .conns-row .bar2 { flex: 1; height: 4px; border-radius: 999px; background: rgba(127,127,127,.15); overflow: hidden; }
.qs-reach-card .conns-row .bar2 i { display: block; height: 100%; border-radius: 999px; background: var(--reach-accent); }
.qs-reach-card .conns-row .cnt { flex: none; color: var(--reach-muted); font-size: 10px; }
.qs-reach-card.summary .conns { padding: 6px 8px; }
.qs-reach-card.summary .conns-row:nth-child(n+4) { display: none; }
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
.qs-reach-card .header-actions { display: flex; align-items: center; justify-content: flex-end; gap: 7px; flex: none; flex-wrap: wrap; }
.qs-reach-card .edit-btn { min-height: 26px; padding: 3px 9px; border: 1px solid var(--reach-line); border-radius: 999px; background: var(--reach-soft); color: var(--reach-muted); font-size: 10px; cursor: pointer; }
.qs-reach-card .edit-btn:hover { color: var(--reach-accent); border-color: var(--reach-accent); }
.qs-reach-card .editor { position: absolute; inset: 0; z-index: 10; display: flex; flex-direction: column; gap: 7px; padding: 11px 13px; border-radius: inherit; background: var(--qs-card-panel, #fff); color: inherit; }
.qs-reach-card .editor-head { display: flex; align-items: center; justify-content: space-between; gap: 10px; }
.qs-reach-card .editor-head strong { font-size: 14px; }
.qs-reach-card .editor-head button { border: 0; background: transparent; color: var(--reach-muted); font-size: 20px; line-height: 1; cursor: pointer; }
.qs-reach-card .editor-list { display: flex; flex-direction: column; gap: 5px; min-height: 0; overflow: auto; }
.qs-reach-card .editor-row { display: grid; grid-template-columns: minmax(70px, .7fr) minmax(140px, 1.8fr) auto; gap: 5px; align-items: center; }
.qs-reach-card .editor-row input { min-width: 0; height: 28px; padding: 4px 7px; border: 1px solid var(--reach-line); border-radius: 6px; background: transparent; color: inherit; font-size: 11px; }
.qs-reach-card .editor-row input:focus { outline: 2px solid var(--reach-accent); outline-offset: 1px; }
.qs-reach-card .editor-row .remove { height: 28px; padding: 0 7px; border: 1px solid var(--reach-line); border-radius: 6px; background: transparent; color: var(--reach-fail); font-size: 10px; cursor: pointer; }
.qs-reach-card .editor-interval { display: flex; align-items: center; gap: 8px; color: var(--reach-muted); font-size: 10px; }
.qs-reach-card .editor-interval input { width: 70px; height: 26px; padding: 2px 6px; border: 1px solid var(--reach-line); border-radius: 6px; background: transparent; color: inherit; font-size: 10px; }
.qs-reach-card .editor-add { align-self: flex-start; padding: 3px 8px; border: 1px dashed var(--reach-line); border-radius: 6px; background: transparent; color: var(--reach-accent); font-size: 10px; cursor: pointer; }
.qs-reach-card .editor-error { padding: 5px 7px; border-radius: 5px; background: var(--reach-fail-soft); color: var(--reach-fail); font-size: 10px; }
.qs-reach-card .editor-actions { display: flex; justify-content: flex-end; gap: 6px; margin-top: auto; }
.qs-reach-card .editor-actions button { min-height: 28px; padding: 4px 9px; border: 1px solid var(--reach-line); border-radius: 6px; background: transparent; color: inherit; font-size: 10px; cursor: pointer; }
.qs-reach-card .editor-actions .primary { border-color: var(--reach-accent); background: var(--reach-accent); color: #fff; }
.qs-reach-card .editor-actions button:disabled { opacity: .5; cursor: not-allowed; }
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
		const data = ref({ checkedAt: 0, interval: 300, sites: [], connections: null });
		const editing = ref(false);
		const draft = ref([]);
		const saving = ref(false);
		const editorError = ref('');
		const draftInterval = ref(5);
		const editorVersion = ref(0);
		const intervalInput = ref(null);
		const refreshing = ref(false);
		let timer = null;

		async function load() {
			try {
				const result = await context.request('/summary');
				const interval = Number(result.interval);
				data.value = {
					checkedAt: Number(result.checkedAt) || 0,
					interval: Number.isFinite(interval) ? interval : 300,
					sites: Array.isArray(result.sites) ? result.sites : [],
					connections: (result.connections && typeof result.connections === 'object') ? result.connections : null
				};
			} catch (e) {
				// Keep the last good result while the probe is restarting.
			}
		}

		async function openEditor() {
			editorError.value = '';
			try {
				const result = await context.request('/sites');
				draft.value = (result.sites || []).map(function(site) {
					return { name: site.name || '', url: site.url || '', short: site.short || '' };
				});
				const interval = Number(result.interval);
				draftInterval.value = Math.max(0, Math.round((Number.isFinite(interval) ? interval : 300) / 60));
				editorVersion.value++;
				editing.value = true;
			} catch (e) {
				editorError.value = '读取站点列表失败';
			}
		}

		function closeEditor() {
			editing.value = false;
			editorError.value = '';
		}

		function addSite() {
			if (draft.value.length >= 20)
				return;
			draft.value.push({ name: '', url: '', short: '' });
		}

		function removeSite(index) {
			draft.value.splice(index, 1);
		}

		async function saveSites() {
			const sites = draft.value.map(function(site) {
				return {
					name: (site.name || '').trim(),
					url: (site.url || '').trim(),
					short: (site.short || '').trim()
				};
			});
			const invalid = sites.some(function(site) {
				return !site.name || !/^https?:\/\//.test(site.url);
			});
			const minutes = Number(intervalInput.value ? intervalInput.value.value : draftInterval.value);

			if (!sites.length || invalid) {
				editorError.value = '每个站点需要名称和 http(s) 地址';
				return;
			}
			if (!Number.isInteger(minutes) || minutes < 0 || minutes > 10080) {
				editorError.value = '自动刷新必须是 0 到 10080 之间的整数分钟';
				return;
			}

			saving.value = true;
			editorError.value = '';
			try {
				const result = await context.request('/sites', {
					method: 'POST',
					headers: { 'Content-Type': 'application/json' },
					body: JSON.stringify({ sites: sites, interval: minutes * 60 })
				});
				if (result.error) {
					editorError.value = result.error;
					return;
				}
				editing.value = false;
				await load();
			} catch (e) {
				editorError.value = '保存失败，请重试';
			} finally {
				saving.value = false;
			}
		}

		async function resetSites() {
			saving.value = true;
			editorError.value = '';
			try {
				const result = await context.request('/reset', { method: 'POST' });
				if (result.error) {
					editorError.value = result.error;
					return;
				}
				draft.value = (result.sites || []).map(function(site) {
					return { name: site.name || '', url: site.url || '', short: site.short || '' };
				});
				const interval = Number(result.interval);
				draftInterval.value = Math.max(0, Math.round((Number.isFinite(interval) ? interval : 300) / 60));
				editorVersion.value++;
				await load();
			} catch (e) {
				editorError.value = '恢复默认失败';
			} finally {
				saving.value = false;
			}
		}

		async function manualRefresh() {
			refreshing.value = true;
			editorError.value = '';
			try {
				await context.request('/refresh', { method: 'POST' });
				data.value = { checkedAt: 0, interval: data.value.interval || 300, sites: [], connections: data.value.connections };
				await load();
			} catch (e) {
				editorError.value = '刷新失败，请重试';
			} finally {
				refreshing.value = false;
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
			const intervalSeconds = Number(data.value.interval) || 0;
			const intervalLabel = intervalSeconds <= 0
				? '已关闭'
				: (intervalSeconds / 60).toFixed(1).replace(/\.0$/, '') + ' 分钟';
			const age = checkedAt ? Math.max(0, Math.floor(Date.now() / 1000) - checkedAt) : 0;
			const checking = refreshing.value || (intervalSeconds > 0 && (!sites.length || age > intervalSeconds + 30));
			const stale = !sites.length || (intervalSeconds > 0 && age > intervalSeconds + 30) || refreshing.value;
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
						h('div', { class: 'sub' }, total ? '当前网络 · ' + total + ' 个测试站点' : '当前网络 · 自定义测试站点')
					])
				]),
				h('div', { class: 'header-actions' }, [
					h('button', { class: 'edit-btn', onClick: manualRefresh, disabled: refreshing.value }, refreshing.value ? '刷新中…' : '刷新'),
					h('button', { class: 'edit-btn', onClick: openEditor, disabled: saving.value }, '编辑站点'),
					h('span', { class: 'pill' + (checking ? ' warn' : (failCount ? ' fail' : '')) }, [
						h('span', { class: 'dot' }),
						checking ? '检测中' : (intervalSeconds <= 0 && !sites.length ? '未检测' : (okCount + '/' + total + ' 可达'))
					])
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
				h('div', { class: 'empty' }, checking ? '正在检测站点可达性…' : (intervalSeconds <= 0 ? '自动刷新已关闭，点击“刷新”检测' : '暂无结果'))
			];

			const conns = data.value.connections;
			const connTop = (conns && Array.isArray(conns.top)) ? conns.top : [];
			const connMax = connTop.length ? (connTop[0].count || 1) : 1;
			const connSection = h('div', { class: 'conns' }, [
				h('div', { class: 'conns-top' }, [
					h('span', { class: 'conns-title' }, '网络连接'),
					h('span', { class: 'conns-total' }, conns ? [h('strong', {}, String(conns.total || 0)), ' 条实时连接'] : '统计中…')
				]),
				conns ? h('div', { class: 'conns-stats' }, [
					h('div', { class: 'conns-stat' }, [h('span', {}, '已建立'), h('strong', {}, String(conns.established || 0))]),
					h('div', { class: 'conns-stat' }, [h('span', {}, 'TCP'), h('strong', {}, String(conns.tcp || 0))]),
					h('div', { class: 'conns-stat' }, [h('span', {}, 'UDP'), h('strong', {}, String(conns.udp || 0))])
				]) : null,
				connTop.length ? h('div', { class: 'conns-list' }, connTop.map(function(entry) {
					return h('div', { class: 'conns-row', title: entry.ip }, [
						h('span', { class: 'ip' }, entry.ip),
						h('span', { class: 'bar2' }, [
							h('i', { style: 'width:' + Math.max(4, Math.round((entry.count || 0) / connMax * 100)) + '%' })
						]),
						h('span', { class: 'cnt' }, String(entry.count || 0))
					]);
				})) : null
			]);

			const editor = editing.value ? h('div', { class: 'editor' }, [
				h('div', { class: 'editor-head' }, [
					h('strong', {}, '编辑测试站点'),
					h('button', { onClick: closeEditor, title: '关闭' }, '×')
				]),
				h('div', { class: 'editor-list' }, draft.value.map(function(site, index) {
					return h('div', { class: 'editor-row' }, [
						h('input', {
							value: site.name || '',
							placeholder: '名称',
							onInput: function(event) { site.name = event.target.value; }
						}),
						h('input', {
							value: site.url || '',
							placeholder: 'https://example.com',
							onInput: function(event) { site.url = event.target.value; }
						}),
						h('button', { class: 'remove', onClick: function() { removeSite(index); } }, '删除')
					]);
				})),
				h('div', { class: 'editor-interval' }, [
					h('label', {}, '自动刷新'),
					h('input', {
						type: 'number',
						min: '0',
						max: '10080',
						step: '1',
						key: editorVersion.value,
						defaultValue: String(draftInterval.value),
						ref: function(el) { intervalInput.value = el; }
					}),
					h('span', {}, '分钟 · 0 = 关闭自动刷新')
				]),
				h('button', {
					class: 'editor-add',
					onClick: addSite,
					disabled: draft.value.length >= 20
				}, '+ 添加站点（' + draft.value.length + '/20）'),
				editorError.value ? h('div', { class: 'editor-error' }, editorError.value) : null,
				h('div', { class: 'editor-actions' }, [
					h('button', { onClick: resetSites, disabled: saving.value }, '恢复默认'),
					h('button', { onClick: closeEditor, disabled: saving.value }, '取消'),
					h('button', { class: 'primary', onClick: saveSites, disabled: saving.value }, saving.value ? '保存中…' : '保存')
				])
			]) : null;

			return h('div', { class: 'qs-reach-card' + (context.form === 'summary' ? ' summary' : '') }, [
				h('style', CSS),
				header,
				summary,
				h('div', { class: 'sites' }, body),
				connSection,
				h('footer', {}, [
					h('span', {}, intervalSeconds <= 0 ? '自动刷新已关闭 · 点击“刷新”手动检测' : (stale ? '首次检测约需几秒 · 每 ' + intervalLabel + ' 更新' : '每 ' + intervalLabel + ' 自动检测 · 5 秒刷新显示')),
					h('span', { class: 'legend' }, [
						h('span', {}, [ h('i'), '可达' ]),
						h('span', { class: 'warn' }, [ h('i'), '受限' ]),
						h('span', { class: 'fail' }, [ h('i'), '不可达' ])
					])
				]),
				editor
			]);
		};
	}
});
