'use strict';
'require view';
'require fs';
'require ui';

var isReadonlyView = !L.hasViewPermission() || null;

var MONTHS = ['', 'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
var DOWS = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];

function parseCronField(expr, minVal, maxVal) {
	var set = {};
	var parts = String(expr || '').trim().split(',');
	for (var i = 0; i < parts.length; i++) {
		var p = parts[i].trim();
		if (!p) return null;
		var step = 1;
		if (p.indexOf('/') >= 0) {
			var sp = p.split('/');
			if (sp.length !== 2) return null;
			p = sp[0];
			step = parseInt(sp[1], 10);
			if (isNaN(step) || step <= 0) return null;
		}
		var start, end;
		if (p === '*') {
			start = minVal;
			end = maxVal;
		} else if (p.indexOf('-') >= 0) {
			var rg = p.split('-');
			if (rg.length !== 2) return null;
			start = parseInt(rg[0], 10);
			end = parseInt(rg[1], 10);
			if (isNaN(start) || isNaN(end) || start > end) return null;
		} else {
			start = parseInt(p, 10);
			end = start;
			if (isNaN(start)) return null;
		}
		if (maxVal === 6 && start === 7) start = 0;
		if (maxVal === 6 && end === 7) end = 0;
		if (start < minVal || end > maxVal) return null;
		for (var v = start; v <= end; v += step)
			set[v] = true;
	}
	return Object.keys(set).length ? set : null;
}

function describeCron(min, hour, dom, mon, dow) {
	var mSet = parseCronField(min, 0, 59);
	var hSet = parseCronField(hour, 0, 23);
	var dSet = parseCronField(dom, 1, 31);
	var moSet = parseCronField(mon, 1, 12);
	var wSet = parseCronField(dow, 0, 6);
	if (!mSet || !hSet || !dSet || !moSet || !wSet)
		return { valid: false, text: _('Invalid cron expression — check field ranges (min 0-59, hour 0-23, dom 1-31, month 1-12, dow 0-6).'), next: [] };

	var parts = [];
	if (min === '*' && hour === '*') {
		parts.push(_('Every minute'));
	} else if (/^\*\/(\d+)$/.test(min) && hour === '*') {
		parts.push(_('Every %s minutes').format(min.slice(2)));
	} else if (/^\d+$/.test(min) && /^\*\/(\d+)$/.test(hour)) {
		parts.push(_('At minute %s, every %s hours').format(min, hour.slice(2)));
	} else if (/^\d+$/.test(min) && hour === '*') {
		parts.push(_('Every hour at minute :%s').format(min.padStart(2, '0')));
	} else if (/^\d+$/.test(min) && /^\d+$/.test(hour)) {
		parts.push(_('At %s:%s').format(hour.padStart(2, '0'), min.padStart(2, '0')));
	} else {
		parts.push(_('Minute [%s], Hour [%s]').format(min, hour));
	}

	if (dom !== '*') {
		if (/^\*\/(\d+)$/.test(dom)) parts.push(_('every %s days').format(dom.slice(2)));
		else parts.push(_('on day %s of month').format(dom));
	}
	if (mon !== '*') {
		var mNames = mon.split(',').map(function (x) {
			var n = parseInt(x, 10);
			return (!isNaN(n) && MONTHS[n]) ? MONTHS[n] : x;
		}).join(', ');
		parts.push(_('in %s').format(mNames));
	}
	if (dow !== '*') {
		var wNames = dow.split(',').map(function (x) {
			var n = parseInt(x, 10);
			if (n === 7) n = 0;
			return (!isNaN(n) && DOWS[n]) ? _(DOWS[n]) : x;
		}).join(', ');
		parts.push(_('on %s').format(wNames));
	} else if (dom === '*') {
		parts.push(_('every day'));
	}

	// Calculate next 3 execution times (up to 366 days ahead)
	var next = [];
	var cur = new Date();
	cur.setSeconds(0, 0);
	cur.setMinutes(cur.getMinutes() + 1);
	var guard = 0;
	while (next.length < 3 && guard < 527040) {
		guard++;
		if (moSet[cur.getMonth() + 1] && dSet[cur.getDate()] && wSet[cur.getDay()] && hSet[cur.getHours()] && mSet[cur.getMinutes()]) {
			var y = cur.getFullYear();
			var mo = String(cur.getMonth() + 1).padStart(2, '0');
			var da = String(cur.getDate()).padStart(2, '0');
			var hh = String(cur.getHours()).padStart(2, '0');
			var mm = String(cur.getMinutes()).padStart(2, '0');
			next.push(y + '-' + mo + '-' + da + ' ' + hh + ':' + mm);
			cur.setMinutes(cur.getMinutes() + 1);
			continue;
		}
		if (!moSet[cur.getMonth() + 1]) {
			cur.setMonth(cur.getMonth() + 1, 1);
			cur.setHours(0, 0, 0, 0);
		} else if (!dSet[cur.getDate()] || !wSet[cur.getDay()]) {
			cur.setDate(cur.getDate() + 1);
			cur.setHours(0, 0, 0, 0);
		} else if (!hSet[cur.getHours()]) {
			cur.setHours(cur.getHours() + 1, 0, 0, 0);
		} else {
			cur.setMinutes(cur.getMinutes() + 1);
		}
	}

	return { valid: true, text: parts.join(', '), next: next };
}

return view.extend({
	load: function () {
		return L.resolveDefault(fs.read('/etc/crontabs/root'), '');
	},

	handleSave: function () {
		var ta = document.getElementById('pa200-crontab-editor');
		var value = (ta.value || '').trim().replace(/\r\n/g, '\n') + '\n';
		return fs.write('/etc/crontabs/root', value).then(function () {
			ta.value = value;
			ui.addNotification(null, E('p', _('Contents have been saved.')), 'info');
			return fs.exec('/etc/init.d/cron', ['reload']);
		}).catch(function (e) {
			ui.addNotification(null, E('p', _('Unable to save contents: %s').format(e.message)), 'error');
		});
	},

	render: function (crontab) {
		var ta = E('textarea', {
			'id': 'pa200-crontab-editor',
			'style': 'width:100%;font-family:monospace;font-size:0.9rem;',
			'rows': 18,
			'disabled': isReadonlyView
		}, [crontab != null ? crontab : '']);

		var mkField = function (val, title) {
			return E('input', {
				'type': 'text',
				'class': 'cbi-input-text',
				'value': val,
				'title': title,
				'style': 'width:76px;text-align:center;font-family:monospace;font-weight:700;font-size:1rem;'
			});
		};

		var fMin = mkField('0', _('Minute (0-59)'));
		var fHour = mkField('4', _('Hour (0-23)'));
		var fDom = mkField('*', _('Day of month (1-31)'));
		var fMon = mkField('*', _('Month (1-12)'));
		var fDow = mkField('*', _('Day of week (0-6, 0=Sun)'));
		var fCmd = E('input', {
			'type': 'text',
			'class': 'cbi-input-text',
			'placeholder': '/usr/sbin/my-script.sh >/dev/null 2>&1',
			'style': 'width:100%;max-width:520px;font-family:monospace;'
		});

		var humanEl = E('div', { 'style': 'font-size:1.1rem;font-weight:600;margin:0.4rem 0;color:#58a6ff;' }, '');
		var nextEl = E('div', { 'style': 'font-size:0.85rem;opacity:0.85;margin-bottom:0.6rem;font-family:monospace;' }, '');
		var previewCode = E('code', { 'style': 'font-size:0.95rem;' }, '');

		function updatePreview() {
			var m = fMin.value.trim() || '*';
			var h = fHour.value.trim() || '*';
			var d = fDom.value.trim() || '*';
			var mo = fMon.value.trim() || '*';
			var w = fDow.value.trim() || '*';
			var info = describeCron(m, h, d, mo, w);
			humanEl.textContent = (info.valid ? '“' + info.text + '”' : info.text);
			humanEl.style.color = info.valid ? '#58a6ff' : '#f85149';
			nextEl.textContent = info.valid && info.next.length
				? (_('Next runs: ') + info.next.join('  |  '))
				: '';
			var cmdStr = fCmd.value.trim() || '<command>';
			previewCode.textContent = [m, h, d, mo, w, cmdStr].join(' ');
		}

		[fMin, fHour, fDom, fMon, fDow, fCmd].forEach(function (el) {
			el.addEventListener('input', updatePreview);
		});

		var presets = [
			[_('Every minute'), '* * * * *'],
			[_('Every 5 min'), '*/5 * * * *'],
			[_('Every 15 min'), '*/15 * * * *'],
			[_('Hourly'), '0 * * * *'],
			[_('Daily 00:00'), '0 0 * * *'],
			[_('Daily 04:00'), '0 4 * * *'],
			[_('Weekly (Sun)'), '0 0 * * 0'],
			[_('Monthly (1st)'), '0 0 1 * *']
		];

		var presetBtns = presets.map(function (p) {
			return E('button', {
				'type': 'button',
				'class': 'btn cbi-button',
				'style': 'margin:2px;',
				'click': function () {
					var parts = p[1].split(' ');
					fMin.value = parts[0];
					fHour.value = parts[1];
					fDom.value = parts[2];
					fMon.value = parts[3];
					fDow.value = parts[4];
					updatePreview();
				}
			}, p[0]);
		});

		var addBtn = E('button', {
			'type': 'button',
			'class': 'btn cbi-button cbi-button-apply',
			'disabled': isReadonlyView,
			'click': function () {
				var m = fMin.value.trim() || '*';
				var h = fHour.value.trim() || '*';
				var d = fDom.value.trim() || '*';
				var mo = fMon.value.trim() || '*';
				var w = fDow.value.trim() || '*';
				var cmd = fCmd.value.trim();
				var info = describeCron(m, h, d, mo, w);
				if (!info.valid) {
					ui.addNotification(null, E('p', info.text), 'warning');
					return;
				}
				if (!cmd) {
					ui.addNotification(null, E('p', _('Please enter a command to execute.')), 'warning');
					return;
				}
				var line = [m, h, d, mo, w, cmd].join(' ');
				var cur = (ta.value || '').replace(/\s+$/, '');
				ta.value = (cur ? cur + '\n' : '') + line + '\n';
				ui.addNotification(null, E('p', _('Task inserted into crontab. Click Save to apply.')), 'info');
			}
		}, _('Insert into Crontab'));

		updatePreview();

		var fieldBox = function (label, sub, input) {
			return E('div', { 'style': 'display:flex;flex-direction:column;align-items:center;gap:2px;' }, [
				E('span', { 'style': 'font-size:0.78rem;font-weight:600;' }, label),
				input,
				E('span', { 'style': 'font-size:0.7rem;opacity:0.7;' }, sub)
			]);
		};

		var builderCard = E('div', {
			'class': 'cbi-section',
			'style': 'padding:1rem;border:1px solid rgba(128,128,128,0.3);border-radius:6px;margin-bottom:1rem;'
		}, [
			E('h3', { 'style': 'margin-top:0;' }, _('Visual Schedule Builder (crontab.guru style)')),
			E('div', { 'style': 'margin-bottom:0.6rem;display:flex;flex-wrap:wrap;gap:4px;' }, presetBtns),
			humanEl,
			nextEl,
			E('div', { 'style': 'display:flex;flex-wrap:wrap;gap:0.75rem;align-items:flex-end;margin:0.6rem 0;' }, [
				fieldBox(_('Minute'), '0-59', fMin),
				fieldBox(_('Hour'), '0-23', fHour),
				fieldBox(_('Day (Month)'), '1-31', fDom),
				fieldBox(_('Month'), '1-12', fMon),
				fieldBox(_('Day (Week)'), '0-6 (0=Sun)', fDow)
			]),
			E('div', { 'style': 'display:flex;flex-wrap:wrap;gap:0.5rem;align-items:center;margin-top:0.6rem;' }, [
				E('strong', {}, _('Command:')),
				fCmd,
				addBtn
			]),
			E('div', { 'style': 'margin-top:0.5rem;font-size:0.82rem;opacity:0.85;' }, [
				_('Generated line: '),
				previewCode
			])
		]);

		return E([
			E('h2', _('Scheduled Tasks')),
			E('p', { 'class': 'cbi-section-descr' }, _('This is the system crontab in which scheduled tasks can be defined.')),
			builderCard,
			E('p', {}, ta)
		]);
	},

	handleSaveApply: null,
	handleReset: null
});
