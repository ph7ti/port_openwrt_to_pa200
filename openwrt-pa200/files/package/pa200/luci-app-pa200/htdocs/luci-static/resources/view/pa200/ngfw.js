'use strict';
'require view';
'require rpc';
'require poll';
'require ui';
'require dom';

const callNgfwTelemetry = rpc.declare({
	object: 'luci.pa200',
	method: 'getNgfwTelemetry',
	expect: {}
});

const callServiceAction = rpc.declare({
	object: 'luci.pa200',
	method: 'setServiceAction',
	params: ['service', 'action'],
	expect: {}
});

const callArpScan = rpc.declare({
	object: 'luci.pa200',
	method: 'runArpScan',
	params: ['iface'],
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

function buildNetifyCard(netify) {
	const running = netify && netify.running;
	const st = (netify && netify.status) || null;

	const headerRight = badge(running ? _('RUNNING') : _('Stopped'), running ? 'ok' : 'muted');

	if (!st) {
		return E('div', { 'class': 'pa200-card' }, [
			E('div', { 'class': 'pa200-card-title' }, [E('span', {}, _('Netifyd L7 DPI / App-ID')), headerRight]),
			E('div', { 'class': 'pa200-kpi-sub' }, _('Waiting for /var/run/netifyd/status.json telemetry.'))
		]);
	}

	const cpuDelta = ((st.cpu_user || 0) - (st.cpu_user_prev || 0)) + ((st.cpu_system || 0) - (st.cpu_system_prev || 0));
	const cpuPct = st.update_interval ? Math.max(0, (cpuDelta / st.update_interval) * 100).toFixed(1) : '0.1';
	const rssMb = st.maxrss_kb ? (st.maxrss_kb / 1024).toFixed(1) : '0';

	const ifaces = st.interfaces || {};
	const stats = st.stats || {};
	const ifRows = Object.keys(ifaces).map(function (ifn) {
		const info = ifaces[ifn] || {};
		const s = stats[ifn] || {};
		return E('tr', { 'class': 'tr' }, [
			E('td', { 'class': 'td' }, E('strong', {}, ifn + ' (' + (info.role || '-') + ')')),
			E('td', { 'class': 'td' }, String(s.ip || 0) + ' pkts'),
			E('td', { 'class': 'td' }, fmtBytes(s.wire_bytes || 0)),
			E('td', { 'class': 'td' }, String(s.tcp || 0) + ' / ' + String(s.udp || 0)),
			E('td', { 'class': 'td' }, String(s.capture_dropped || 0))
		]);
	});

	const devs = st.devices || {};
	const devCount = Object.keys(devs).length;

	return E('div', { 'class': 'pa200-card' }, [
		E('div', { 'class': 'pa200-card-title' }, [
			E('span', {}, _('Netifyd L7 DPI (Agent ') + (st.agent_version || '-') + ')'),
			headerRight
		]),
		E('div', { 'class': 'pa200-grid' }, [
			E('div', {}, [
				E('div', { 'class': 'pa200-kpi-val' }, String(st.flow_count || 0) + ' ' + _('flows')),
				E('div', { 'class': 'pa200-kpi-sub' }, _('Uptime: ') + fmtDur(st.uptime || 0))
			]),
			E('div', {}, [
				E('div', { 'class': 'pa200-kpi-val' }, cpuPct + '% CPU'),
				E('div', { 'class': 'pa200-kpi-sub' }, _('Max RSS: ') + rssMb + ' MB')
			]),
			E('div', {}, [
				E('div', { 'class': 'pa200-kpi-val' }, String(st.dhc_size || 0) + ' DNS'),
				E('div', { 'class': 'pa200-kpi-sub' }, String(devCount) + _(' active L2 devices seen'))
			])
		]),
		E('table', { 'class': 'table' }, [
			E('tr', { 'class': 'tr table-titles' }, [
				E('th', { 'class': 'th' }, _('Interface')),
				E('th', { 'class': 'th' }, _('IP Packets')),
				E('th', { 'class': 'th' }, _('Wire Bytes')),
				E('th', { 'class': 'th' }, _('TCP / UDP')),
				E('th', { 'class': 'th' }, _('Dropped'))
			])
		].concat(ifRows))
	]);
}

function buildSnortAndCrowdsec(data, onAction) {
	const snort = data.snort || {};
	const cs = data.crowdsec || {};

	const snortBtn = E('button', {
		'class': 'btn cbi-button ' + (snort.running ? 'cbi-button-reset' : 'cbi-button-apply'),
		'click': function () { onAction('snort', snort.running ? 'stop' : 'start'); }
	}, snort.running ? _('Stop Snort 3') : _('Start Snort 3'));

	const csBtn = E('button', {
		'class': 'btn cbi-button ' + (cs.running ? 'cbi-button-reset' : 'cbi-button-apply'),
		'click': function () { onAction('crowdsec', cs.running ? 'stop' : 'start'); }
	}, cs.running ? _('Stop CrowdSec') : _('Start CrowdSec'));

	const csBouncerBtn = E('button', {
		'class': 'btn cbi-button ' + (cs.bouncer_running ? 'cbi-button-reset' : 'cbi-button-apply'),
		'click': function () { onAction('crowdsec-firewall-bouncer', cs.bouncer_running ? 'stop' : 'start'); }
	}, cs.bouncer_running ? _('Stop Bouncer') : _('Start Bouncer'));

	const snortAlertsText = (snort.alerts && snort.alerts.length)
		? snort.alerts.join('\n')
		: _('No Snort 3 alerts logged yet.');

	const decisions = Array.isArray(cs.decisions) ? cs.decisions : [];
	const bouncers = Array.isArray(cs.bouncers) ? cs.bouncers : [];
	const collections = Array.isArray(cs.collections) ? cs.collections : [];

	let csBody;
	if (!cs.running) {
		csBody = E('div', { 'class': 'pa200-kpi-sub' }, [
			_('CrowdSec LAPI is in standby. To initialize Hub collections on first run via SSH:'),
			E('pre', { 'class': 'pa200-pre', 'style': 'margin-top:0.4rem;' },
				'cscli hub update && cscli collections install crowdsecurity/linux crowdsecurity/sshd\ncscli machines add -a -f /etc/crowdsec/local_api_credentials.yaml --force')
		]);
	} else {
		const decRows = decisions.slice(0, 15).map(function (d) {
			return E('tr', { 'class': 'tr' }, [
				E('td', { 'class': 'td' }, E('code', {}, d.value || '-')),
				E('td', { 'class': 'td' }, d.type || 'ban'),
				E('td', { 'class': 'td' }, d.scenario || '-'),
				E('td', { 'class': 'td' }, d.duration || '-')
			]);
		});
		csBody = E('div', { 'class': 'pa200-wrap' }, [
			E('div', { 'class': 'pa200-kpi-sub' }, [
				_('Active Decisions: ') + decisions.length,
				' · ',
				_('Bouncers: ') + bouncers.length,
				' · ',
				_('Collections: ') + collections.length
			]),
			decRows.length ? E('table', { 'class': 'table' }, [
				E('tr', { 'class': 'tr table-titles' }, [
					E('th', { 'class': 'th' }, _('Source IP')),
					E('th', { 'class': 'th' }, _('Type')),
					E('th', { 'class': 'th' }, _('Scenario')),
					E('th', { 'class': 'th' }, _('Duration'))
				])
			].concat(decRows)) : E('div', { 'class': 'pa200-kpi-sub' }, _('No active CrowdSec bans/decisions.'))
		]);
	}

	return E('div', { 'class': 'pa200-grid-2' }, [
		// Snort 3 Card
		E('div', { 'class': 'pa200-card' }, [
			E('div', { 'class': 'pa200-card-title' }, [
				E('span', {}, _('Snort 3 IDS / IPS')),
				badge(snort.running ? _('RUNNING') : _('Standby'), snort.running ? 'ok' : 'muted')
			]),
			E('div', { 'class': 'pa200-kpi-sub' }, [
				_('Mode: '), E('strong', {}, (snort.mode || 'ids').toUpperCase()),
				' · DAQ: ', E('strong', {}, snort.method || 'pcap'),
				' · Iface: ', E('strong', {}, snort.iface || 'eth0'),
				E('br'),
				_('HOME_NET: '), E('code', {}, snort.home_net || '192.168.1.0/24'),
				' · NFQ Queues: ', String(snort.nfq_queues || '4')
			]),
			E('div', { 'class': 'pa200-actions-bar' }, [snortBtn]),
			E('pre', { 'class': 'pa200-pre' }, snortAlertsText)
		]),

		// CrowdSec Card
		E('div', { 'class': 'pa200-card' }, [
			E('div', { 'class': 'pa200-card-title' }, [
				E('span', {}, _('CrowdSec Behavioral IPS & LAPI')),
				E('div', { 'class': 'pa200-actions-bar' }, [
					badge(cs.running ? _('LAPI ON') : _('LAPI OFF'), cs.running ? 'ok' : 'muted'),
					badge(cs.bouncer_running ? _('Bouncer ON') : _('Bouncer OFF'), cs.bouncer_running ? 'ok' : 'muted')
				])
			]),
			E('div', { 'class': 'pa200-actions-bar' }, [
				csBtn,
				csBouncerBtn,
				E('a', { 'class': 'btn cbi-button', 'href': L.url('admin/network/firewall/crowdsec-firewall-bouncer') }, _('Bouncer Config'))
			]),
			csBody
		])
	]);
}

function buildAddrwatchAndRouting(data, onAction, scanBox, runScanFn) {
	const aw = data.addrwatch || {};
	const rv = data.routing_vpn || {};
	const neighs = aw.neighbors || [];

	const awBtn = E('button', {
		'class': 'btn cbi-button ' + (aw.running ? 'cbi-button-reset' : 'cbi-button-apply'),
		'click': function () { onAction('addrwatch', aw.running ? 'stop' : 'start'); }
	}, aw.running ? _('Stop addrwatch') : _('Start addrwatch'));

	const neighRows = neighs.slice(0, 20).map(function (n) {
		return E('tr', { 'class': 'tr' }, [
			E('td', { 'class': 'td' }, E('code', {}, n.ip)),
			E('td', { 'class': 'td' }, n.dev),
			E('td', { 'class': 'td' }, E('code', {}, n.mac)),
			E('td', { 'class': 'td' }, n.state)
		]);
	});

	return E('div', { 'class': 'pa200-grid-2' }, [
		// addrwatch & LAN Discovery
		E('div', { 'class': 'pa200-card' }, [
			E('div', { 'class': 'pa200-card-title' }, [
				E('span', {}, _('addrwatch & LAN ARP Discovery')),
				badge(aw.running ? _('RUNNING') : _('Standby'), aw.running ? 'ok' : 'muted')
			]),
			E('div', { 'class': 'pa200-actions-bar' }, [
				awBtn,
				E('button', {
					'class': 'btn cbi-button cbi-button-action',
					'click': function () { runScanFn('br-lan'); }
				}, _('Scan br-lan (arp-scan)')),
				E('button', {
					'class': 'btn cbi-button',
					'click': function () { runScanFn('lan0'); }
				}, _('Scan lan0'))
			]),
			scanBox,
			neighRows.length ? E('table', { 'class': 'table' }, [
				E('tr', { 'class': 'tr table-titles' }, [
					E('th', { 'class': 'th' }, _('IPv4')),
					E('th', { 'class': 'th' }, _('Dev')),
					E('th', { 'class': 'th' }, _('MAC')),
					E('th', { 'class': 'th' }, _('State'))
				])
			].concat(neighRows)) : E('div', { 'class': 'pa200-kpi-sub' }, _('No IPv4 ARP entries.')),
			(aw.logs && aw.logs.length)
				? E('pre', { 'class': 'pa200-pre' }, aw.logs.join('\n'))
				: E('div', { 'class': 'pa200-kpi-sub' }, _('No addrwatch events logged.'))
		]),

		// FRR & strongSwan
		E('div', { 'class': 'pa200-card' }, [
			E('div', { 'class': 'pa200-card-title' }, [
				E('span', {}, _('FRR Dynamic Routing & IPsec IKEv2')),
				E('div', { 'class': 'pa200-actions-bar' }, [
					badge(rv.zebra_running ? 'FRR ON' : 'FRR OFF', rv.zebra_running ? 'ok' : 'muted'),
					badge(rv.charon_running ? 'strongSwan ON' : 'strongSwan OFF', rv.charon_running ? 'ok' : 'muted')
				])
			]),
			E('div', { 'class': 'pa200-kpi-sub' }, [
				'Zebra: ', rv.zebra_running ? _('UP') : _('down'),
				' · BGPd: ', rv.bgpd_running ? _('UP') : _('standby'),
				' · OSPFd: ', rv.ospfd_running ? _('UP') : _('standby')
			]),
			E('pre', { 'class': 'pa200-pre' }, rv.frr_summary || _('FRR Zebra is not running.')),
			E('div', { 'class': 'pa200-actions-bar' }, [
				E('a', { 'class': 'btn cbi-button', 'href': L.url('admin/status/strongswan') }, _('strongSwan Status')),
				E('a', { 'class': 'btn cbi-button', 'href': L.url('admin/vpn/strongswan-swanctl') }, _('IPsec Config'))
			]),
			E('pre', { 'class': 'pa200-pre' }, (rv.swan_sas && rv.swan_sas.length) ? rv.swan_sas : _('No active strongSwan IKEv2 SAs.'))
		])
	]);
}

return view.extend({
	load: function () {
		return callNgfwTelemetry();
	},

	render: function (initialData) {
		const root = E('div', { 'class': 'pa200-wrap' });
		const netifyBox = E('div', {});
		const secBox = E('div', {});
		const awBox = E('div', {});
		const scanBox = E('div', {});

		function doArpScan(iface) {
			dom.content(scanBox, E('div', { 'class': 'pa200-kpi-sub' }, _('Running arp-scan on ') + iface + '...'));
			return callArpScan(iface).then(function (res) {
				if (!res || res.ok === false) {
					dom.content(scanBox, E('div', { 'class': 'alert-message warning' }, (res && res.error) || _('arp-scan failed')));
					return;
				}
				const hosts = res.hosts || [];
				if (!hosts.length) {
					dom.content(scanBox, E('div', { 'class': 'pa200-kpi-sub' }, _('No hosts responded on ') + res.iface));
					return;
				}
				const rows = hosts.map(function (h) {
					return E('tr', { 'class': 'tr' }, [
						E('td', { 'class': 'td' }, E('code', {}, h.ip)),
						E('td', { 'class': 'td' }, E('code', {}, h.mac)),
						E('td', { 'class': 'td' }, h.vendor || _('Unknown'))
					]);
				});
				dom.content(scanBox, [
					E('div', { 'class': 'pa200-kpi-sub', 'style': 'margin-bottom:0.35rem;' }, res.summary || (hosts.length + _(' hosts found'))),
					E('table', { 'class': 'table' }, [
						E('tr', { 'class': 'tr table-titles' }, [
							E('th', { 'class': 'th' }, _('IP')),
							E('th', { 'class': 'th' }, _('MAC')),
							E('th', { 'class': 'th' }, _('Vendor'))
						])
					].concat(rows))
				]);
			}).catch(function (err) {
				dom.content(scanBox, E('div', { 'class': 'alert-message warning' }, String(err)));
			});
		}

		function doSvcAction(svc, action) {
			return callServiceAction(svc, action).then(function (res) {
				if (res && res.ok === false) {
					ui.addNotification(null, E('p', {}, _('Service error: ') + (res.error || svc)), 'error');
				} else {
					ui.addNotification(null, E('p', {}, svc + ': ' + action + _(' completed.')), 'info');
				}
				return refresh();
			});
		}

		function updateAll(d) {
			d = d || {};
			dom.content(netifyBox, buildNetifyCard(d.netifyd || {}));
			dom.content(secBox, buildSnortAndCrowdsec(d, doSvcAction));
			dom.content(awBox, buildAddrwatchAndRouting(d, doSvcAction, scanBox, doArpScan));
		}

		function refresh() {
			return callNgfwTelemetry().then(updateAll);
		}

		root.appendChild(E('link', { 'rel': 'stylesheet', 'href': L.resource('pa200/pa200.css') }));
		root.appendChild(E('div', { 'class': 'pa200-header-bar' }, [
			E('div', { 'class': 'pa200-title-block' }, [
				E('h2', {}, _('PA-200 NGFW & SOC Live Telemetry')),
				E('div', { 'class': 'pa200-subtitle' }, _('Real-time L7 DPI (Netifyd), Snort 3 IDS/IPS, CrowdSec LAPI, addrwatch/ARP, FRR & strongSwan'))
			]),
			E('div', { 'class': 'pa200-actions-bar' }, [
				E('button', {
					'class': 'btn cbi-button cbi-button-action',
					'click': refresh
				}, _('Refresh Now'))
			])
		]));
		root.appendChild(netifyBox);
		root.appendChild(secBox);
		root.appendChild(awBox);

		updateAll(initialData);
		poll.add(refresh, 5);

		return root;
	},

	handleSave: null,
	handleSaveApply: null,
	handleReset: null
});
