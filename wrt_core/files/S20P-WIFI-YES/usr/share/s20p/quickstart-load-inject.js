
/* S20P: show system load on the quickstart System Info card.
 * The quickstart backend (usr/sbin/quickstart) reports cpuUsage/temp/memory
 * but no load average. Fetch /proc/loadavg via the sysload controller and
 * append a load fact next to the uptime fact in both SystemInfo (full) and
 * SystemOverview (summary) renderings. Defensive: never throws. */
(function () {
	try {
		var MARK = 's20p-load-fact';
		var lastText = '';
		function loadText(d) {
			if (!d) return '';
			function f(n) { return (typeof n === 'number' && isFinite(n)) ? n.toFixed(2) : '--'; }
			return f(d.load1) + ' / ' + f(d.load5) + ' / ' + f(d.load15);
		}
		function makeFact(text) {
			var div = document.createElement('div');
			div.className = 'system-fact';
			div.id = MARK;
			var dt = document.createElement('dt');
			dt.className = 'system-fact-label';
			dt.textContent = '系统负载 (1/5/15分钟)';
			var dd = document.createElement('dd');
			dd.className = 'system-fact-value';
			dd.textContent = text;
			div.appendChild(dt);
			div.appendChild(dd);
			return div;
		}
		function inject() {
			try {
				if (document.getElementById(MARK)) return;
				var full = document.querySelector('[data-system-fact="uptime"]');
				if (full && full.parentNode) {
					full.parentNode.appendChild(makeFact(lastText || '…'));
					return;
				}
				var sum = document.querySelector('.system-overview-uptime');
				if (sum) {
					var span = document.createElement('span');
					span.id = MARK;
					span.textContent = ' · 负载 ' + (lastText || '…');
					sum.appendChild(span);
				}
			} catch (e) { /* never break the dashboard */ }
		}
		function refresh() {
			try {
				fetch('/cgi-bin/luci/admin/services/sysload/card/summary', { credentials: 'same-origin' })
					.then(function (r) { return r.ok ? r.json() : null; })
					.then(function (d) {
						if (!d) return;
						lastText = loadText(d);
						var el = document.getElementById(MARK);
						if (el) {
							if (el.tagName === 'DD' || el.classList.contains('system-fact-value')) {
								el.textContent = lastText;
							} else {
								var dd = el.querySelector('dd');
								if (dd) dd.textContent = lastText;
								else if (el.tagName === 'SPAN') el.textContent = ' · 负载 ' + lastText;
							}
						} else {
							inject();
						}
					})
					.catch(function () { /* keep last good text */ });
			} catch (e) { }
		}
		refresh();
		setInterval(refresh, 5000);
		var obs = new MutationObserver(function () {
			try {
				if (!document.getElementById(MARK)) inject();
			} catch (e) { }
		});
		if (document.body) obs.observe(document.body, { childList: true, subtree: true });
		else document.addEventListener('DOMContentLoaded', function () {
			if (document.body) obs.observe(document.body, { childList: true, subtree: true });
			inject();
		});
	} catch (e) { }
})();
