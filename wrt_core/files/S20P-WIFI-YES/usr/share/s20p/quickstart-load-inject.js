
/* S20P: system card enhancement for the quickstart dashboard.
 * The upstream SystemInfo card shows CPU/temp/memory gauges and facts but
 * no load average and no disk usage. This injector (defensive, append-only
 * DOM additions so Vue re-renders do not break):
 *  - puts a load strip (1/5/15 min) on top via flex order,
 *  - shrinks the three gauges via zoom,
 *  - adds a disk-usage column on the right (df via sysload/card/disks),
 *  - in the summary form, appends load + disk usage to the uptime line.
 * Data: /cgi-bin/luci/admin/services/sysload/card/{summary,disks}. */
(function () {
	try {
		var LOAD_ID = 's20p-load-strip';
		var DISK_ID = 's20p-disk-col';
		var STYLE_ID = 's20p-sysinfo-style';
		var SUM_LOAD_ID = 's20p-sum-load';
		var CSS = [
			'.system-composition.s20p-laid { display:flex; flex-wrap:wrap; gap:10px 16px; align-items:flex-start; }',
			'.s20p-load-strip { order:-1; flex:1 1 100%; display:flex; gap:18px; align-items:baseline; flex-wrap:wrap; }',
			'.s20p-load-strip .sl-num { font-size:20px; font-weight:700; font-variant-numeric:tabular-nums; }',
			'.s20p-load-strip .sl-lab { font-size:11px; opacity:.72; margin-right:4px; }',
			'.s20p-load-strip .sl-state { margin-left:auto; font-size:12px; font-weight:600; }',
			'.s20p-disk-col { flex:1 1 220px; min-width:180px; display:flex; flex-direction:column; gap:6px; }',
			'.s20p-disk-head { font-size:12px; font-weight:600; }',
			'.s20p-disk-row { display:flex; flex-direction:column; gap:2px; }',
			'.s20p-disk-top { display:flex; justify-content:space-between; gap:8px; font-size:11px; font-variant-numeric:tabular-nums; }',
			'.s20p-disk-top .mp { font-weight:600; overflow:hidden; text-overflow:ellipsis; white-space:nowrap; }',
			'.s20p-disk-sub { font-size:10px; opacity:.72; overflow:hidden; text-overflow:ellipsis; white-space:nowrap; }',
			'.s20p-disk-bar { height:5px; border-radius:999px; background:rgba(127,127,127,.18); overflow:hidden; }',
			'.s20p-disk-bar i { display:block; height:100%; border-radius:999px; }'
		].join('\n');

		var loadState = { one: '--', five: '--', fifteen: '--', state: '' };
		var diskRows = [];

		function ensureStyle() {
			if (document.getElementById(STYLE_ID)) return;
			var st = document.createElement('style');
			st.id = STYLE_ID;
			st.textContent = CSS;
			(document.head || document.documentElement).appendChild(st);
		}

		function fmt(n) { return (typeof n === 'number' && isFinite(n)) ? n.toFixed(2) : '--'; }
		function humanKB(kb) {
			if (typeof kb !== 'number' || !isFinite(kb)) return '--';
			if (kb >= 1048576) return (kb / 1048576).toFixed(1) + ' GB';
			if (kb >= 1024) return (kb / 1024).toFixed(1) + ' MB';
			return kb + ' KB';
		}
		function barColor(pct) {
			return pct >= 90 ? '#c24141' : (pct >= 75 ? '#f59e0b' : '#3b82f6');
		}

		function renderLoadStrip(el) {
			el.textContent = '';
			function cell(label, val) {
				var s = document.createElement('span');
				var l = document.createElement('span');
				l.className = 'sl-lab'; l.textContent = label;
				var n = document.createElement('span');
				n.className = 'sl-num'; n.textContent = val;
				s.appendChild(l); s.appendChild(n);
				return s;
			}
			el.appendChild(cell('1分钟', loadState.one));
			el.appendChild(cell('5分钟', loadState.five));
			el.appendChild(cell('15分钟', loadState.fifteen));
			var st = document.createElement('span');
			st.className = 'sl-state';
			st.textContent = loadState.state;
			el.appendChild(st);
		}

		function renderDisks(el) {
			el.textContent = '';
			var head = document.createElement('div');
			head.className = 's20p-disk-head';
			head.textContent = '磁盘信息';
			el.appendChild(head);
			if (!diskRows.length) {
				var empty = document.createElement('div');
				empty.className = 's20p-disk-sub';
				empty.textContent = '暂无已挂载磁盘';
				el.appendChild(empty);
				return;
			}
			diskRows.forEach(function (d) {
				var row = document.createElement('div');
				row.className = 's20p-disk-row';
				var top = document.createElement('div');
				top.className = 's20p-disk-top';
				var mp = document.createElement('span');
				mp.className = 'mp';
				mp.textContent = d.mount + ' · ' + d.pct + '%';
				var sz = document.createElement('span');
				sz.textContent = humanKB(d.used) + ' / ' + humanKB(d.size);
				top.appendChild(mp); top.appendChild(sz);
				var bar = document.createElement('div');
				bar.className = 's20p-disk-bar';
				var fill = document.createElement('i');
				fill.style.width = Math.min(100, Math.max(0, d.pct)) + '%';
				fill.style.background = barColor(d.pct);
				bar.appendChild(fill);
				var sub = document.createElement('div');
				sub.className = 's20p-disk-sub';
				sub.textContent = (d.model ? d.model + ' · ' : '') + d.fs;
				row.appendChild(top); row.appendChild(bar); row.appendChild(sub);
				el.appendChild(row);
			});
		}

		function applyLayout() {
			try {
				var comp = document.querySelector('.system-composition');
				if (!comp) {
					var sum = document.querySelector('.system-overview-uptime');
					if (sum && !document.getElementById(SUM_LOAD_ID)) {
						var span = document.createElement('span');
						span.id = SUM_LOAD_ID;
						span.textContent = diskLine();
						sum.appendChild(span);
					}
					return;
				}
				comp.classList.add('s20p-laid');
				// Shrink the three gauges (first child block) via zoom.
				var gauges = comp.children[0];
				if (gauges && gauges.style.zoom !== '0.78') gauges.style.zoom = '0.78';
				var strip = document.getElementById(LOAD_ID);
				if (!strip) {
					strip = document.createElement('div');
					strip.className = 's20p-load-strip';
					strip.id = LOAD_ID;
					comp.appendChild(strip);
				}
				renderLoadStrip(strip);
				var col = document.getElementById(DISK_ID);
				if (!col) {
					col = document.createElement('div');
					col.className = 's20p-disk-col';
					col.id = DISK_ID;
					comp.appendChild(col);
				}
				renderDisks(col);
			} catch (e) { }
		}

		function diskLine() {
			if (!diskRows.length) return '';
			var parts = diskRows.map(function (d) { return d.mount + ' ' + d.pct + '%'; });
			return ' · 磁盘 ' + parts.join(' · ');
		}

		function refresh() {
			try {
				fetch('/cgi-bin/luci/admin/services/sysload/card/summary', { credentials: 'same-origin' })
					.then(function (r) { return r.ok ? r.json() : null; })
					.then(function (d) {
						if (d) {
							loadState.one = fmt(d.load1);
							loadState.five = fmt(d.load5);
							loadState.fifteen = fmt(d.load15);
							var cores = d.cores || 4;
							loadState.state = d.load1 >= cores ? '繁忙' : (d.load1 >= cores / 2 ? '中等' : '空闲');
						}
						return fetch('/cgi-bin/luci/admin/services/sysload/card/disks', { credentials: 'same-origin' });
					})
					.then(function (r) { return (r && r.ok) ? r.json() : null; })
					.then(function (d) {
						if (d && Array.isArray(d.disks)) diskRows = d.disks;
						applyLayout();
					})
					.catch(function () { applyLayout(); });
			} catch (e) { }
		}

		ensureStyle();
		refresh();
		setInterval(refresh, 5000);
		var obs = new MutationObserver(function () {
			try {
				if (document.querySelector('.system-composition') && !document.getElementById(LOAD_ID)) applyLayout();
				if (document.querySelector('.system-overview-uptime') && !document.getElementById(SUM_LOAD_ID)) applyLayout();
			} catch (e) { }
		});
		function watch() {
			if (document.body) obs.observe(document.body, { childList: true, subtree: true });
			else setTimeout(watch, 300);
		}
		watch();
	} catch (e) { }
})();
