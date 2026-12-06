'use strict';
'require view';
'require form';
'require uci';
'require rpc';
'require poll';
'require ui';
'require dom';

const callLoadBalancerStatus = rpc.declare({
	object: 'luci.pa200',
	method: 'getLoadBalancerStatus',
	expect: {}
});

const callMwanStatus = rpc.declare({
	object: 'mwan3',
	method: 'status',
	expect: {}
});

const callSetMwanPolicy = rpc.declare({
	object: 'luci.pa200',
	method: 'setMwanPolicy',
	params: ['policy', 'wan_weight', 'wanb_weight'],
	expect: {}
});

const callConfigureWan2 = rpc.declare({
	object: 'luci.pa200',
	method: 'configureWan2',
	params: ['action', 'port', 'policy'],
	expect: {}
});

const callApplyHaproxyConfig = rpc.declare({
	object: 'luci.pa200',
	method: 'applyHaproxyConfig',
	expect: {}
});

function badge(text, cls) {
	return E('span', { 'class': 'pa200-badge ' + (cls || 'muted') }, text);
}

function fmtBytes(b) {
	b = Number(b || 0);
	if (b >= 1073741824) return (b / 1073741824).toFixed(2) + ' GiB';
	if (b >= 1048576) return (b / 1048576).toFixed(2) + ' MiB';
	if (b >= 1024) return (b / 1024).toFixed(1) + ' KiB';
	return b + ' B';
}

function fmtDur(sec) {
	sec = Number(sec || 0);
	const d = Math.floor(sec / 86400);
	const h = Math.floor((sec % 86400) / 3600);
	const m = Math.floor((sec % 3600) / 60);
	return (d > 0 ? d + 'd ' : '') + h + 'h ' + m + 'm';
}

function buildMwanLiveCards(mwan) {
	const ifaces = (mwan.status && mwan.status.interfaces) || {};
	const keys = Object.keys(ifaces).filter(function (k) {
		return ifaces[k] && (ifaces[k].enabled || k === 'wan' || k === 'wanb');
	});

	if (!keys.length) {
		return E('div', { 'class': 'pa200-kpi-sub' }, _('No Multi-WAN tracking interfaces active yet.'));
	}

	return E('div', { 'class': 'pa200-grid' }, keys.map(function (name) {
		const info = ifaces[name] || {};
		const st = info.status || (info.enabled ? 'offline' : 'disabled');
		const cls = st === 'online' ? 'ok' : (info.enabled ? 'crit' : 'muted');
		const tracks = (info.track_ip || []).map(function (t) {
			const tCls = t.status === 'up' ? 'ok' : 'crit';
			return E('span', { 'style': 'margin-right:0.35rem;display:inline-block;margin-top:0.2rem;' },
				badge(t.ip + ' (' + (t.latency || 0) + 'ms)', tCls));
		});

		return E('div', { 'class': 'pa200-card' }, [
			E('div', { 'class': 'pa200-card-title' }, [
				E('span', {}, 'WAN: ' + name.toUpperCase()),
				badge(st.toUpperCase(), cls)
			]),
			E('div', { 'class': 'pa200-kpi-val' }, info.enabled ? ('Score ' + (info.score != null ? info.score : '-')) : _('Standby')),
			E('div', { 'class': 'pa200-kpi-sub' }, [
				info.enabled
					? (_('Uptime: ') + fmtDur(info.uptime || 0) + ' · ' + _('Lost: ') + (info.lost || 0))
					: _('Disabled in /etc/config/mwan3'),
				E('div', {}, tracks)
			])
		]);
	}));
}

function buildHaproxyStatsCard(ha) {
	const running = ha.running;
	const stats = ha.stats || [];
	const host = window.location.hostname || '192.168.1.1';
	const statsUrl = 'http://' + host + ':' + (ha.stats_port || '8404') + '/stats';

	const rows = stats.map(function (s) {
		const st = s.status || '-';
		const cls = (st === 'UP' || st === 'OPEN') ? 'ok' : (st.indexOf('DOWN') >= 0 ? 'crit' : 'info');
		return E('tr', { 'class': 'tr' }, [
			E('td', { 'class': 'td' }, E('strong', {}, s.pxname)),
			E('td', { 'class': 'td' }, s.svname),
			E('td', { 'class': 'td' }, badge(st, cls)),
			E('td', { 'class': 'td' }, String(s.scur) + ' / ' + String(s.smax)),
			E('td', { 'class': 'td' }, String(s.stot)),
			E('td', { 'class': 'td' }, fmtBytes(s.bin) + ' / ' + fmtBytes(s.bout)),
			E('td', { 'class': 'td' }, String(s.chkfail))
		]);
	});

	return E('div', { 'class': 'pa200-card' }, [
		E('div', { 'class': 'pa200-card-title' }, [
			E('span', {}, _('HAProxy 3.0 L4/L7 Load Balancer Live Stats')),
			E('div', { 'class': 'pa200-actions-bar' }, [
				badge(running ? _('RUNNING') : _('Standby'), running ? 'ok' : 'muted'),
				(running && ha.stats_enabled)
					? E('a', { 'class': 'btn cbi-button', 'href': statsUrl, 'target': '_blank', 'rel': 'noopener' }, _('Open HAProxy Stats'))
					: E('span', {})
			])
		]),
		rows.length ? E('table', { 'class': 'table' }, [
			E('tr', { 'class': 'tr table-titles' }, [
				E('th', { 'class': 'th' }, _('Pool')),
				E('th', { 'class': 'th' }, _('Backend / Frontend')),
				E('th', { 'class': 'th' }, _('Status')),
				E('th', { 'class': 'th' }, _('Cur / Max')),
				E('th', { 'class': 'th' }, _('Total Req')),
				E('th', { 'class': 'th' }, _('In / Out')),
				E('th', { 'class': 'th' }, _('Chk Fails'))
			])
		].concat(rows)) : E('div', { 'class': 'pa200-kpi-sub' },
			running
				? _('HAProxy is running. Add and enable a backend pool below, then click Save & Apply.')
				: _('HAProxy is currently in standby. Enable HAProxy and at least one pool below, then click Save & Apply.'))
	]);
}

return view.extend({
	load: function () {
		return Promise.all([
			callLoadBalancerStatus(),
			L.resolveDefault(callMwanStatus(), {}),
			uci.load('pa200_lb')
		]);
	},

	render: function (data) {
		const initialStatus = data[0] || {};
		if (initialStatus.mwan3) {
			initialStatus.mwan3.status = data[1] || {};
		}
		const mwanLiveBox = E('div', {});
		const mwanCtrlBox = E('div', {});
		const haLiveBox = E('div', {});

		let m, s, o;

		m = new form.Map('pa200_lb', _('HAProxy 3.0 L4/L7 Server Load Balancer'),
			_('Configure reverse-proxy and TCP/HTTP load-balancing pools across internal servers. Saving and applying validates syntax with "haproxy -c", writes /etc/haproxy.cfg, and reloads HAProxy.'));

		s = m.section(form.NamedSection, 'main', 'globals', _('HAProxy Global Settings'));
		s.anonymous = false;
		s.addremove = false;

		o = s.option(form.Flag, 'enabled', _('Enable HAProxy Load Balancer'));
		o.default = '0';
		o.rmempty = false;

		o = s.option(form.Value, 'maxconn', _('Global Max Connections'));
		o.datatype = 'range(64,65535)';
		o.default = '8192';

		o = s.option(form.Flag, 'stats_enabled', _('Enable Built-in Web Stats (/stats)'));
		o.default = '1';

		o = s.option(form.Value, 'stats_port', _('Web Stats Port'));
		o.datatype = 'port';
		o.default = '8404';
		o.depends('stats_enabled', '1');

		o = s.option(form.Value, 'stats_user', _('Stats Username (Optional)'));
		o.default = 'admin';
		o.depends('stats_enabled', '1');

		o = s.option(form.Value, 'stats_pass', _('Stats Password (Optional)'),
			_('Leave empty to allow passwordless stats access, or set a password for HTTP Basic Auth.'));
		o.password = true;
		o.optional = true;
		o.depends('stats_enabled', '1');

		o = s.option(form.Flag, 'stats_socket', _('Enable Admin Unix Socket (/var/run/haproxy.sock)'),
			_('Required for live backend health & session telemetry in LuCI above.'));
		o.default = '1';

		// Backend Pools
		s = m.section(form.TypedSection, 'pool', _('Load Balancer Pools (Virtual Services)'));
		s.anonymous = false;
		s.addremove = true;

		o = s.option(form.Flag, 'enabled', _('Enable Pool'));
		o.default = '1';
		o.rmempty = false;

		o = s.option(form.ListValue, 'mode', _('Protocol Mode'));
		o.value('http', _('HTTP (L7 Reverse Proxy)'));
		o.value('tcp', _('TCP (L4 Stream Load Balancer)'));
		o.default = 'http';

		o = s.option(form.Value, 'listen_addr', _('Listen IP Address'),
			_('Use 0.0.0.0 for all interfaces, or a specific LAN/WAN/VIP address.'));
		o.default = '0.0.0.0';
		o.datatype = 'ipaddr';

		o = s.option(form.Value, 'listen_port', _('Listen Port'));
		o.datatype = 'port';
		o.default = '8080';

		o = s.option(form.ListValue, 'balance', _('Balancing Algorithm'));
		o.value('roundrobin', _('Round Robin (weighted)'));
		o.value('leastconn', _('Least Connections'));
		o.value('source', _('Source IP Hash (sticky IP)'));
		o.value('uri', _('URI Hash (HTTP only)'));
		o.default = 'roundrobin';

		o = s.option(form.Flag, 'health_check', _('Active Backend Health Checks'),
			_('Automatically removes unhealthy backend servers and restores them when healthy.'));
		o.default = '1';

		o = s.option(form.Value, 'httpchk_path', _('HTTP Health Check Path'));
		o.default = '/';
		o.depends('mode', 'http');

		o = s.option(form.Flag, 'x_forwarded_for', _('Forward Client IP (X-Forwarded-For)'));
		o.default = '1';
		o.depends('mode', 'http');

		o = s.option(form.Flag, 'sticky_cookie', _('Cookie Session Persistence (SERVERID)'));
		o.default = '0';
		o.depends('mode', 'http');

		o = s.option(form.DynamicList, 'server', _('Backend Servers'),
			_('Format: "<name> <ip>:<port> [weight=N] [maxconn=N]" (e.g. srv1 192.168.1.10:80 weight=2).'));
		o.placeholder = 'srv1 192.168.1.10:80 weight=1';

		function renderMwanControls(mwan) {
			mwan = mwan || {};
			const polSelect = E('select', { 'class': 'cbi-input-select', 'style': 'width:auto;' }, [
				E('option', { 'value': 'balanced', 'selected': mwan.policy === 'balanced' ? 'selected' : null }, _('Balanced (Active-Active Multi-WAN)')),
				E('option', { 'value': 'wan_wanb', 'selected': mwan.policy === 'wan_wanb' ? 'selected' : null }, _('Failover: WAN1 Primary -> WAN2 Backup')),
				E('option', { 'value': 'wanb_wan', 'selected': mwan.policy === 'wanb_wan' ? 'selected' : null }, _('Failover: WAN2 Primary -> WAN1 Backup')),
				E('option', { 'value': 'wan_only', 'selected': mwan.policy === 'wan_only' ? 'selected' : null }, _('WAN1 Only')),
				E('option', { 'value': 'wanb_only', 'selected': mwan.policy === 'wanb_only' ? 'selected' : null }, _('WAN2 Only'))
			]);

			const w1Input = E('input', {
				'type': 'number', 'min': '1', 'max': '100',
				'class': 'cbi-input-text', 'style': 'width:70px;',
				'value': String(mwan.wan_weight || 3)
			});
			const w2Input = E('input', {
				'type': 'number', 'min': '1', 'max': '100',
				'class': 'cbi-input-text', 'style': 'width:70px;',
				'value': String(mwan.wanb_weight || 3)
			});

			const wan2PortSelect = E('select', { 'class': 'cbi-input-select', 'style': 'width:auto;' }, [
				E('option', { 'value': 'lan1' }, 'Port 2 (lan1)'),
				E('option', { 'value': 'lan2' }, 'Port 3 (lan2)'),
				E('option', { 'value': 'lan3' }, 'Port 4 (lan3)'),
				E('option', { 'value': 'eth1' }, 'USB Ethernet (eth1)')
			]);

			const wan2ModeSelect = E('select', { 'class': 'cbi-input-select', 'style': 'width:auto;' }, [
				E('option', { 'value': 'balanced' }, _('Balanced (Load Sharing)')),
				E('option', { 'value': 'wan_wanb' }, _('Failover (Backup Only)'))
			]);

			const wan2Box = mwan.wanb_device
				? E('div', { 'class': 'pa200-actions-bar' }, [
					badge(_('WAN2 Active on ') + mwan.wanb_device, 'ok'),
					E('button', {
						'class': 'btn cbi-button cbi-button-reset',
						'click': function () {
							callConfigureWan2('disable', mwan.wanb_device, 'wan_only').then(function (res) {
								if (res && res.ok) {
									ui.addNotification(null, E('p', {}, _('Secondary WAN (wanb) disabled and port restored to br-lan.')), 'info');
								} else {
									ui.addNotification(null, E('p', {}, (res && res.error) || _('Failed to disable WAN2')), 'error');
								}
								return refresh();
							});
						}
					}, _('Disable WAN2 & Restore to LAN'))
				])
				: E('div', { 'class': 'pa200-actions-bar' }, [
					wan2PortSelect,
					wan2ModeSelect,
					E('button', {
						'class': 'btn cbi-button cbi-button-apply',
						'click': function () {
							const port = wan2PortSelect.value;
							const pol = wan2ModeSelect.value;
							callConfigureWan2('enable', port, pol).then(function (res) {
								if (res && res.ok) {
									ui.addNotification(null, E('p', {}, _('Secondary WAN (wanb) enabled on ') + port + _(' with policy ') + pol + '.'), 'info');
								} else {
									ui.addNotification(null, E('p', {}, (res && res.error) || _('Failed to enable WAN2')), 'error');
								}
								return refresh();
							});
						}
					}, _('Enable Secondary WAN (wanb)'))
				]);

			dom.content(mwanCtrlBox, E('div', { 'class': 'pa200-grid-2' }, [
				E('div', { 'class': 'pa200-card' }, [
					E('div', { 'class': 'pa200-card-title' }, E('span', {}, _('Multi-WAN Policy & Weights'))),
					E('div', { 'class': 'pa200-actions-bar' }, [
						polSelect,
						E('span', {}, _('WAN1 Weight:')), w1Input,
						E('span', {}, _('WAN2 Weight:')), w2Input,
						E('button', {
							'class': 'btn cbi-button cbi-button-apply',
							'click': function () {
								callSetMwanPolicy(polSelect.value, Number(w1Input.value || 3), Number(w2Input.value || 3)).then(function (res) {
									if (res && res.ok) {
										ui.addNotification(null, E('p', {}, _('MWAN3 policy updated to ') + polSelect.value + '.'), 'info');
									} else {
										ui.addNotification(null, E('p', {}, (res && res.error) || _('Failed to update MWAN3 policy')), 'error');
									}
									return refresh();
								});
							}
						}, _('Apply Policy'))
					])
				]),
				E('div', { 'class': 'pa200-card' }, [
					E('div', { 'class': 'pa200-card-title' }, E('span', {}, _('Quick Secondary WAN (WAN2) Port Setup'))),
					E('div', { 'class': 'pa200-kpi-sub' }, _('Convert an unused PA-200 LAN port (lan1–lan3) or USB-Ethernet adapter into DHCP WAN2 (wanb) in one click.')),
					wan2Box
				])
			]));
		}

		function updateStatus(st) {
			st = st || {};
			dom.content(mwanLiveBox, buildMwanLiveCards(st.mwan3 || {}));
			dom.content(haLiveBox, buildHaproxyStatsCard(st.haproxy || {}));
		}

		function fetchCombinedStatus() {
			return Promise.all([
				callLoadBalancerStatus(),
				L.resolveDefault(callMwanStatus(), {})
			]).then(function (res) {
				const st = res[0] || {};
				if (st.mwan3) {
					st.mwan3.status = res[1] || {};
				}
				return st;
			});
		}

		function refresh() {
			return fetchCombinedStatus().then(function (st) {
				updateStatus(st);
				renderMwanControls((st && st.mwan3) || {});
			});
		}

		return m.render().then(function (mapEl) {
			const root = E('div', { 'class': 'pa200-wrap' }, [
				E('link', { 'rel': 'stylesheet', 'href': L.resource('pa200/pa200.css') }),
				E('div', { 'class': 'pa200-header-bar' }, [
					E('div', { 'class': 'pa200-title-block' }, [
						E('h2', {}, _('PA-200 Unified Load Balancer (Multi-WAN & HAProxy)')),
						E('div', { 'class': 'pa200-subtitle' }, _('Outbound Multi-WAN Load Sharing / Failover (MWAN3) + L4/L7 Server Load Balancing (HAProxy 3.0)'))
					]),
					E('div', { 'class': 'pa200-actions-bar' }, [
						E('button', {
							'class': 'btn cbi-button cbi-button-action',
							'click': refresh
						}, _('Refresh')),
						E('a', {
							'class': 'btn cbi-button',
							'href': L.url('admin/network/mwan3/interface')
						}, _('Advanced MWAN3'))
					])
				]),
				E('div', { 'class': 'pa200-card' }, [
					E('div', { 'class': 'pa200-card-title' }, [
						E('span', {}, _('Multi-WAN Outbound Load Balancing (MWAN3)')),
						badge((initialStatus.mwan3 && initialStatus.mwan3.running) ? _('RUNNING') : _('Standby'),
							(initialStatus.mwan3 && initialStatus.mwan3.running) ? 'ok' : 'muted')
					]),
					mwanLiveBox
				]),
				mwanCtrlBox,
				haLiveBox,
				mapEl
			]);

			updateStatus(initialStatus);
			renderMwanControls(initialStatus.mwan3 || {});
			poll.add(function () {
				return fetchCombinedStatus().then(updateStatus);
			}, 5);

			return root;
		});
	},

	handleSaveApply: function (ev, mode) {
		return this.handleSave(ev)
			.then(function () {
				return ui.changes.apply(mode == '0');
			})
			.then(function () {
				return callApplyHaproxyConfig().then(function (res) {
					if (res && res.ok === false) {
						ui.addNotification(null, E('p', {}, res.error || _('HAProxy configuration apply failed.')), 'error');
					} else {
						ui.addNotification(null, E('p', {}, _('HAProxy configuration validated and applied.')), 'info');
					}
				});
			});
	}
});
