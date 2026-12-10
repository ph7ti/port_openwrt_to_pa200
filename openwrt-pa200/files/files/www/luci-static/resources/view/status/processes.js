'use strict';
'require view';
'require fs';
'require ui';
'require rpc';
'require poll';

var callPa200ProcessStats = rpc.declare({
	object: 'luci.pa200',
	method: 'getProcessStats',
	expect: {}
});

var callLuciProcessList = rpc.declare({
	object: 'luci',
	method: 'getProcessList',
	expect: { result: [] }
});

function fmtRss(kb) {
	kb = Number(kb || 0);
	if (kb <= 0) return '';
	if (kb >= 1024 * 1024) return ' (' + (kb / (1024 * 1024)).toFixed(2) + ' GB)';
	if (kb >= 1024) return ' (' + (kb / 1024).toFixed(1) + ' MB)';
	return ' (' + kb + ' KB)';
}

return view.extend({
	sortBy: 'CPU_NUM',
	sortDesc: true,
	filterText: '',
	lastData: [],

	fetchProcesses: function () {
		return callPa200ProcessStats().then(function (res) {
			if (res && Array.isArray(res.result) && res.result.length)
				return res.result;
			return callLuciProcessList();
		}).catch(function () {
			return callLuciProcessList();
		});
	},

	load: function () {
		return this.fetchProcesses();
	},

	handleSignal: function (signum, pid) {
		return fs.exec('/bin/kill', ['-%d'.format(signum), '%s'.format(pid)]).then(L.bind(function () {
			return this.fetchProcesses().then(L.bind(function (processes) {
				this.lastData = processes;
				this.updateTable('.table', processes);
			}, this));
		}, this)).catch(function (e) {
			ui.addNotification(null, E('p', e.message));
		});
	},

	setSort: function (col) {
		if (this.sortBy === col) {
			this.sortDesc = !this.sortDesc;
		} else {
			this.sortBy = col;
			this.sortDesc = (col !== 'PID' && col !== 'USER');
		}
		this.updateTable('.table', this.lastData);
	},

	updateTable: function (table, processes) {
		var list = (processes || []).slice();
		var q = (this.filterText || '').trim().toLowerCase();
		if (q) {
			list = list.filter(function (p) {
				return String(p.PID || '').indexOf(q) >= 0 ||
					String(p.USER || '').toLowerCase().indexOf(q) >= 0 ||
					String(p.COMMAND || '').toLowerCase().indexOf(q) >= 0;
			});
		}

		var key = this.sortBy;
		var desc = this.sortDesc ? -1 : 1;
		list.sort(function (a, b) {
			if (key === 'PID') return desc * (Number(a.PID || 0) - Number(b.PID || 0));
			if (key === 'USER') return desc * String(a.USER || '').localeCompare(String(b.USER || ''));
			var av = Number(a[key] != null ? a[key] : parseFloat(a[key === 'CPU_NUM' ? '%CPU' : '%MEM'] || 0));
			var bv = Number(b[key] != null ? b[key] : parseFloat(b[key === 'CPU_NUM' ? '%CPU' : '%MEM'] || 0));
			if (av !== bv) return desc * (av - bv);
			return Number(a.PID || 0) - Number(b.PID || 0);
		});

		var rows = [];
		for (var i = 0; i < list.length; i++) {
			var proc = list[i];
			var cpuStr = proc['%CPU'] || '0.0%';
			var memStr = (proc['%MEM'] || '0.00%') + fmtRss(proc.RSS_KB);
			rows.push([
				proc.PID,
				proc.USER,
				E('span', { 'style': 'word-break: break-word' }, proc.COMMAND),
				cpuStr,
				memStr,
				E('div', { 'class': 'nowrap' }, [
					E('button', { 'class': 'btn cbi-button-action', 'click': ui.createHandlerFn(this, 'handleSignal', 1, proc.PID) }, _('Hang Up')),
					' ',
					E('button', { 'class': 'btn cbi-button-negative', 'click': ui.createHandlerFn(this, 'handleSignal', 15, proc.PID) }, _('Terminate')),
					' ',
					E('button', { 'class': 'btn cbi-button-negative', 'click': ui.createHandlerFn(this, 'handleSignal', 9, proc.PID) }, _('Kill'))
				])
			]);
		}
		cbi_update_table(table, rows, E('em', _('No information available')));
	},

	render: function (processes) {
		this.lastData = processes || [];
		var self = this;

		var searchInput = E('input', {
			'type': 'text',
			'class': 'cbi-input-text',
			'placeholder': _('Filter by PID, owner, or command...'),
			'style': 'max-width:300px;margin-right:0.5rem;',
			'input': function (ev) {
				self.filterText = ev.target.value || '';
				self.updateTable('.table', self.lastData);
			}
		});

		var refreshBtn = E('button', {
			'class': 'btn cbi-button cbi-button-action',
			'click': function () {
				return self.fetchProcesses().then(function (data) {
					self.lastData = data;
					self.updateTable('.table', data);
				});
			}
		}, _('Refresh'));

		var thLink = function (label, key) {
			return E('th', {
				'class': 'th',
				'style': 'cursor:pointer;user-select:none;',
				'title': _('Click to sort'),
				'click': function () { self.setSort(key); }
			}, label + ' ⇅');
		};

		var tbl = E('table', { 'class': 'table' }, [
			E('tr', { 'class': 'tr table-titles' }, [
				thLink(_('PID'), 'PID'),
				thLink(_('Owner'), 'USER'),
				E('th', { 'class': 'th' }, _('Command')),
				thLink(_('CPU usage (%)'), 'CPU_NUM'),
				thLink(_('Memory usage (%)'), 'MEM_NUM'),
				E('th', { 'class': 'th center nowrap cbi-section-actions' })
			])
		]);

		var v = E([], [
			E('h2', _('Processes')),
			E('div', { 'class': 'cbi-map-descr' }, _('Real-time process CPU (%) and physical RSS memory usage sampled directly from /proc (sorted by highest CPU usage by default).')),
			E('div', { 'style': 'margin:0.6rem 0;display:flex;align-items:center;flex-wrap:wrap;gap:0.4rem;' }, [
				searchInput,
				refreshBtn
			]),
			tbl
		]);

		this.updateTable(tbl, this.lastData);

		poll.add(L.bind(function () {
			return this.fetchProcesses().then(L.bind(function (data) {
				this.lastData = data;
				this.updateTable(tbl, data);
			}, this));
		}, this), 5);

		return v;
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
