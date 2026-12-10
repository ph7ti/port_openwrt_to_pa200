'use strict';
'require view';
'require dom';
'require poll';
'require ui';
'require uci';
'require rpc';
'require statistics.rrdtool as rrdtool';

var callRrdStatsStatus = rpc.declare({
	object: 'luci.pa200',
	method: 'getRrdStatsStatus',
	expect: {}
});

var callSaveRrdRetention = rpc.declare({
	object: 'luci.pa200',
	method: 'saveRrdRetention',
	params: ['retention_value', 'retention_unit', 'max_size_mb', 'interval'],
	expect: {}
});

var pollFn = null, activePlugin = null, activeInstance = null;

return view.extend({
	load: function () {
		return Promise.all([
			rrdtool.load(),
			L.resolveDefault(callRrdStatsStatus(), {})
		]);
	},

	updatePluginTab: function (host, span, time, ev) {
		var container = ev.target,
			width = Math.max(200, container.offsetWidth - 100),
			plugin = ev.detail.tab,
			render_instances = [],
			plugin_instances = rrdtool.pluginInstances(host.value, plugin),
			cache = {};
		activePlugin = plugin;
		dom.content(container, [E('p', {}, [E('em', { 'class': 'spinning' }, [_('Loading data…')])])]);
		for (var i = 0; i < plugin_instances.length; i++) {
			if (rrdtool.hasInstanceDetails(host.value, plugin, plugin_instances[i])) {
				render_instances.push([
					plugin_instances[i],
					plugin_instances[i] ? '%s: %s'.format(rrdtool.pluginTitle(plugin), plugin_instances[i]) : rrdtool.pluginTitle(plugin)
				]);
			}
		}
		if (render_instances.length == 0 || render_instances.length > 1) {
			render_instances.unshift(['-', '%s: %s'.format(rrdtool.pluginTitle(plugin), _('Overview'))]);
		}
		Promise.all(render_instances.map(function (instance) {
			if (instance[0] == '-') {
				var tasks = [];
				for (var i = 0; i < plugin_instances.length; i++)
					tasks.push(rrdtool.render(plugin, plugin_instances[i], true, host.value, span.value, width, null, cache));
				return Promise.all(tasks).then(function (blobs) { return Array.prototype.concat.apply([], blobs); });
			} else {
				return rrdtool.render(plugin, instance[0], false, host.value, span.value, width, null, cache);
			}
		})).then(function (blobs) {
			var multiple = blobs.length > 1;
			dom.content(container, E('div', {}, blobs.map(function (blobs, i) {
				var plugin_instance = i ? render_instances[i][0] : plugin_instances.join('|'),
					title = render_instances[i][1];
				return E('div', {
					'class': 'center',
					'data-tab': multiple ? i : null,
					'data-tab-title': multiple ? title : null,
					'data-plugin': plugin,
					'data-plugin-instance': plugin_instance,
					'data-is-index': i || render_instances.length == 1 ? null : true,
					'cbi-tab-active': function (ev) { activeInstance = ev.target.getAttribute('data-plugin-instance'); }
				}, blobs.map(function (blob) {
					return E('img', { 'src': URL.createObjectURL(new Blob([blob], { type: 'image/png' })) });
				}));
			})));
			if (multiple)
				ui.tabs.initTabGroup(container.lastElementChild.childNodes);
			else
				activeInstance = plugin_instances.join('|');
		});
	},

	updateGraphs: function (host, span, time, container) {
		var plugin_names = rrdtool.pluginNames(host.value);
		container.querySelectorAll('img').forEach(function (img) { URL.revokeObjectURL(img.src); });
		dom.content(container, null);
		if (container.hasAttribute('data-initialized')) {
			container.removeAttribute('data-initialized');
			container.parentNode.removeChild(container.previousElementSibling);
		}
		for (var i = 0; i < plugin_names.length; i++) {
			if (!rrdtool.hasDefinition(plugin_names[i]))
				continue;
			container.appendChild(E('div', {
				'data-tab': plugin_names[i],
				'data-tab-title': rrdtool.pluginTitle(plugin_names[i]),
				'cbi-tab-active': L.bind(this.updatePluginTab, this, host, span, time)
			}, [E('p', {}, [E('em', { 'class': 'spinning' }, [_('Loading data…')])])]));
		}
		ui.tabs.initTabGroup(container.childNodes);
	},

	refreshGraphs: function (host, span, time, container) {
		var div = document.querySelector('[data-plugin="%s"][data-plugin-instance="%s"]'.format(activePlugin, activeInstance || ''));
		if (!div) return Promise.resolve();
		var width = Math.max(200, container.offsetWidth - 100),
			render_instances = activeInstance.split(/\|/);
		return Promise.all(render_instances.map(function (render_instance) {
			return rrdtool.render(activePlugin, render_instance || '', div.hasAttribute('data-is-index'), host.value, span.value, width);
		})).then(function (blobs) {
			return Array.prototype.concat.apply([], blobs);
		}).then(function (blobs) {
			return Promise.all(blobs.map(function (blob) {
				return new Promise(function (resolveFn) {
					var img = E('img', { 'src': URL.createObjectURL(new Blob([blob], { type: 'image/png' })) });
					img.onload = function () { resolveFn(img); };
					img.onerror = function () { resolveFn(img); };
				});
			})).then(function (imgs) {
				while (div.childNodes.length > imgs.length)
					div.removeChild(div.lastElementChild);
				for (var i = 0; i < imgs.length; i++) {
					if (i < div.childNodes.length) {
						URL.revokeObjectURL(div.childNodes[i].src);
						div.childNodes[i].src = imgs[i].src;
					} else {
						div.appendChild(E('img', { 'src': imgs[i].src }));
					}
				}
			});
		});
	},

	togglePolling: function (host, span, time, container) {
		if (pollFn) {
			poll.remove(pollFn);
			pollFn = null;
		}
		if (time.value != '0') {
			pollFn = L.bind(this.refreshGraphs, this, host, span, time, container);
			poll.add(pollFn, +time.value);
		}
	},

	render: function (data) {
		var rrdStats = (data && data[1]) || {};
		var hosts = rrdtool.hostInstances();
		return hosts.length ? this.renderGraphs(rrdStats) : this.renderNoData();
	},

	renderNoData: function () {
		ui.showModal(_('No RRD data found'), [
			E('p', {}, _('There is no RRD data available yet to render graphs.')),
			E('p', {}, _('You need to configure <em>collectd</em> to gather data into <em>.rrd</em> files.')),
			E('div', { 'class': 'right' }, [
				E('button', { 'class': 'cbi-button', 'click': function () { location.href = 'collectd'; } }, [_('Set up collectd')])
			])
		]);
	},

	renderGraphs: function (rrdStats) {
		var hostSel = E('select', { 'style': 'max-width:170px', 'data-name': 'host' },
			rrdtool.hostInstances().map(function (host) {
				return E('option', { 'selected': (rrdtool.opts.host == host) ? 'selected' : null }, [host]);
			})
		);

		// Always offer short intervals (5min, 15min, 30min, 1hour) + all configured RRATimespans
		var baseShort = ['5min', '15min', '30min', '1hour'];
		var cfgSpans = L.toArray(uci.get('luci_statistics', 'collectd_rrdtool', 'RRATimespans'));
		var mergedSpans = [];
		baseShort.concat(cfgSpans).forEach(function (s) {
			if (s && mergedSpans.indexOf(s) < 0) mergedSpans.push(s);
		});

		var spanSel = E('select', { 'style': 'max-width:170px', 'data-name': 'timespan' },
			mergedSpans.map(function (span) {
				return E('option', { 'value': span, 'selected': (rrdtool.opts.timespan == span) ? 'selected' : null }, [span]);
			})
		);

		var timeSel = E('select', { 'style': 'max-width:170px', 'data-name': 'refresh' }, [
			E('option', { 'value': 0 }, [_('Do not refresh')]),
			E('option', { 'value': 5 }, [_('Every 5 seconds')]),
			E('option', { 'value': 15 }, [_('Every 15 seconds')]),
			E('option', { 'value': 30 }, [_('Every 30 seconds')]),
			E('option', { 'value': 60 }, [_('Every minute')])
		]);

		// Retention & DB Size Limit controls
		var retVal = E('input', {
			'type': 'number', 'min': '1', 'max': '3650', 'class': 'cbi-input-text',
			'style': 'width:75px;', 'value': String(rrdStats.retention_value || 1)
		});
		var retUnit = E('select', { 'style': 'width:110px;' }, [
			E('option', { 'value': 'day', 'selected': rrdStats.retention_unit === 'day' ? 'selected' : null }, _('Days')),
			E('option', { 'value': 'week', 'selected': rrdStats.retention_unit === 'week' ? 'selected' : null }, _('Weeks')),
			E('option', { 'value': 'month', 'selected': rrdStats.retention_unit === 'month' ? 'selected' : null }, _('Months')),
			E('option', { 'value': 'year', 'selected': (!rrdStats.retention_unit || rrdStats.retention_unit === 'year') ? 'selected' : null }, _('Years'))
		]);
		var maxSizeInp = E('input', {
			'type': 'number', 'min': '0', 'max': '4096', 'class': 'cbi-input-text',
			'style': 'width:85px;', 'value': String(rrdStats.max_size_mb != null ? rrdStats.max_size_mb : 50)
		});
		var intvInp = E('input', {
			'type': 'number', 'min': '5', 'max': '300', 'class': 'cbi-input-text',
			'style': 'width:70px;', 'value': String(rrdStats.interval || 15)
		});

		var dbSummary = E('span', { 'style': 'font-size:0.85rem;opacity:0.85;' },
			_('RRD DB: ') + (rrdStats.size_mb != null ? rrdStats.size_mb + ' MB' : '0 MB') +
			(rrdStats.max_size_mb > 0 ? (' / ' + rrdStats.max_size_mb + ' MB') : (' (' + _('unlimited') + ')')) +
			' · ' + (rrdStats.file_count || 0) + ' ' + _('files') + ' (' + (rrdStats.data_dir || '/tmp/rrd') + ')'
		);

		var saveRetBtn = E('button', {
			'class': 'btn cbi-button cbi-button-apply',
			'click': function () {
				return callSaveRrdRetention(
					parseInt(retVal.value, 10) || 1,
					retUnit.value,
					parseInt(maxSizeInp.value, 10) || 0,
					parseInt(intvInp.value, 10) || 15
				).then(function (res) {
					if (res && res.ok) {
						ui.addNotification(null, E('p', _('Retention policy saved (%s, max %s MB). Collectd restarted.').format(res.timespans, res.max_size_mb)), 'info');
					} else {
						ui.addNotification(null, E('p', (res && res.error) || _('Failed to save retention policy')), 'error');
					}
				});
			}
		}, _('Save Retention Policy'));

		var retPanel = E('details', {
			'style': 'margin:0.6rem 0;padding:0.6rem 0.9rem;border:1px solid rgba(128,128,128,0.3);border-radius:6px;'
		}, [
			E('summary', { 'style': 'cursor:pointer;font-weight:600;' }, [
				_('Database Retention & Size Limit'), ' — ', dbSummary
			]),
			E('div', { 'style': 'margin-top:0.65rem;display:flex;flex-wrap:wrap;gap:0.75rem;align-items:center;' }, [
				E('span', {}, [_('Keep history for: '), retVal, ' ', retUnit]),
				E('span', {}, [_('Max DB size (MB, 0=unlimited): '), maxSizeInp]),
				E('span', {}, [_('Collect interval (s): '), intvInp]),
				saveRetBtn
			]),
			E('div', { 'style': 'margin-top:0.4rem;font-size:0.8rem;opacity:0.8;' },
				_('RRD databases are circular ring buffers: data older than the retention window is overwritten automatically. When DB size approaches the configured MB limit, the oldest RRD files are pruned automatically.')
			)
		]);

		var graphDiv = E('div', { 'data-name': 'graphs' });
		var view = E([], [
			E('h2', {}, [_('Statistics')]),
			E('div', {}, [
				E('p', { 'class': 'controls' }, [
					E('span', { 'class': 'nowrap' }, [
						hostSel,
						E('button', { 'class': 'cbi-button cbi-button-apply', 'click': ui.createHandlerFn(this, 'updateGraphs', hostSel, spanSel, timeSel, graphDiv) }, [_('Display Host »')])
					]), ' ',
					E('span', { 'class': 'nowrap' }, [
						spanSel,
						E('button', { 'class': 'cbi-button cbi-button-apply', 'click': ui.createHandlerFn(this, 'updateGraphs', hostSel, spanSel, timeSel, graphDiv) }, [_('Display timespan »')])
					]), ' ',
					E('span', { 'class': 'nowrap' }, [
						timeSel,
						E('button', { 'class': 'cbi-button cbi-button-apply', 'click': ui.createHandlerFn(this, 'togglePolling', hostSel, spanSel, timeSel, graphDiv) }, [_('Apply interval »')])
					])
				]),
				retPanel,
				E('hr'),
				graphDiv
			])
		]);

		requestAnimationFrame(L.bind(this.updateGraphs, this, hostSel, spanSel, timeSel, graphDiv));
		var resizeTimeout;
		var rgCallback = L.bind(this.refreshGraphs, this, hostSel, spanSel, timeSel, graphDiv);
		addEventListener('resize', function () {
			clearTimeout(resizeTimeout);
			resizeTimeout = setTimeout(rgCallback, 250);
		});
		return view;
	},

	handleSave: null,
	handleSaveApply: null,
	handleReset: null
});
