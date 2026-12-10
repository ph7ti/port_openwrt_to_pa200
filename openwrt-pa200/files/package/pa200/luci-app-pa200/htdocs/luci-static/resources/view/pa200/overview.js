'use strict';
'require view';
'require rpc';
'require poll';
'require ui';
'require dom';

const callHardwareStatus = rpc.declare({
	object: 'luci.pa200',
	method: 'getHardwareStatus',
	expect: {}
});

const callServicesStatus = rpc.declare({
	object: 'luci.pa200',
	method: 'getServicesStatus',
	expect: {}
});

const callServiceAction = rpc.declare({
	object: 'luci.pa200',
	method: 'setServiceAction',
	params: ['service', 'action'],
	expect: {}
});

const callIdentifyAppliance = rpc.declare({
	object: 'luci.pa200',
	method: 'identifyAppliance',
	params: ['duration'],
	expect: {}
});

function fmtTemp(mc) {
	if (mc == null) return _('N/A');
	return (mc / 1000).toFixed(1) + ' °C';
}

function fmtUptime(sec) {
	sec = Number(sec || 0);
	const d = Math.floor(sec / 86400);
	const h = Math.floor((sec % 86400) / 3600);
	const m = Math.floor((sec % 3600) / 60);
	const parts = [];
	if (d > 0) parts.push(d + 'd');
	if (h > 0 || d > 0) parts.push(h + 'h');
	parts.push(m + 'm');
	return parts.join(' ');
}

function fmtMb(kb) {
	if (kb == null) return '0 MB';
	return Math.round(kb / 1024) + ' MB';
}

function fmtGb(kb) {
	if (kb == null) return '0 GB';
	return (kb / (1024 * 1024)).toFixed(2) + ' GB';
}

function badge(text, cls) {
	return E('span', { 'class': 'pa200-badge ' + (cls || 'muted') }, text);
}

function tempLevel(mc, thresh) {
	if (mc == null) return 'muted';
	const c = mc / 1000;
	if (c >= (thresh.temp_crit || 69)) return 'crit';
	if (c >= (thresh.temp_high || 65)) return 'warn';
	return 'ok';
}

function buildBezel(hw) {
	const leds = hw.leds || [];
	const ledMap = {};
	leds.forEach(function (l) {
		ledMap[l.short_name] = l.brightness === 1;
	});

	function pickColor(group) {
		if (ledMap['red:' + group]) return 'red';
		if (ledMap['amber:' + group]) return 'amber';
		if (ledMap['green:' + group]) return 'green';
		return '';
	}

	const bezelLedDefs = [
		{ label: 'PWR', color: pickColor('power') },
		{ label: 'STAT', color: pickColor('status') },
		{ label: 'ALM', color: pickColor('alarm') },
		{ label: 'HA', color: pickColor('ha') },
		{ label: 'TEMP', color: pickColor('temp') },
		{ label: 'FAN', color: pickColor('fan') }
	];

	const ledNodes = bezelLedDefs.map(function (item) {
		return E('div', { 'class': 'pa200-led-pill' }, [
			E('div', { 'class': 'pa200-led-dot ' + item.color }),
			E('div', { 'class': 'pa200-led-label' }, item.label)
		]);
	});

	const ports = (hw.ports || []).filter(function (p) {
		return p.iface !== 'br-lan';
	});

	const portNodes = ports.map(function (p) {
		const isUp = p.operstate === 'up';
		const spd = isUp ? (p.speed ? p.speed + 'M' : 'UP') : 'DOWN';
		const shortLbl = p.iface === 'mgmt0' ? 'MGMT' : p.iface.toUpperCase();
		return E('div', { 'class': 'pa200-rj45' + (isUp ? ' up' : '') }, [
			E('div', { 'class': 'pa200-rj45-name' }, shortLbl),
			E('div', { 'class': 'pa200-rj45-spd' }, spd)
		]);
	});

	return E('div', { 'class': 'pa200-bezel' }, [
		E('div', { 'class': 'pa200-bezel-brand' }, [
			E('strong', {}, 'PALO ALTO PA-200'),
			E('span', {}, 'MERLIN CPLD ' + (hw.cpld && hw.cpld.regs && hw.cpld.regs.version ? hw.cpld.regs.version : 'hw'))
		]),
		E('div', { 'class': 'pa200-bezel-leds' }, ledNodes),
		E('div', { 'class': 'pa200-bezel-ports' }, portNodes)
	]);
}

function buildTopCards(hw, svcData) {
	const sys = hw.system || {};
	const cpu = hw.cpu || {};
	const mem = hw.memory || {};
	const therm = hw.thermals || {};
	const thresh = therm.thresholds || {};
	const fans = hw.fans || {};
	const fan2 = fans.fan2 || {};
	const fan1 = fans.fan1 || {};
	const ct = (svcData && svcData.conntrack) || { count: 0, max: 0 };

	const cpuPct = Math.min(100, Math.max(0, Number(cpu.total_pct || 0)));
	const cpuPctStr = cpuPct.toFixed(1) + '%';
	const cpuBarCls = cpuPct >= 90 ? 'crit' : (cpuPct >= 70 ? 'warn' : 'info');
	const cpuCoreStr = (cpu.cores && cpu.cores.length)
		? cpu.cores.map(function (c) { return 'C' + c.id + ': ' + Number(c.pct || 0).toFixed(0) + '%'; }).join(' · ')
		: ('Cores ' + (sys.cpu_online || '0-1'));

	const memUsedKb = Math.max(0, (mem.total_kb || 0) - (mem.avail_kb || 0));
	const memPct = mem.total_kb ? Math.min(100, Math.round((memUsedKb / mem.total_kb) * 100)) : 0;
	const edacOk = (mem.edac_ue || 0) === 0;

	const diskTotal = sys.root_total_kb || 1;
	const diskPct = Math.min(100, Math.round(((sys.root_used_kb || 0) / diskTotal) * 100));

	const ctPct = ct.max ? Math.min(100, Math.round((ct.count / ct.max) * 100)) : 0;

	const cpuLvl = tempLevel(therm.cpu_mc, thresh);
	const dimms = therm.dimms || [];
	const dimmText = dimms.length
		? dimms.map(function (d) { return d.label + ': ' + fmtTemp(d.temp_mc); }).join(' · ')
		: _('No jc42 DIMM sensors');

	const pwmPct = fan2.pwm != null ? Math.round((fan2.pwm / 240) * 100) : 0;
	const fan1On = (fan1.rpm || 0) >= 500 || (fan1.pwm || 0) > 0;

	return E('div', { 'class': 'pa200-grid' }, [
		// System & CPU
		E('div', { 'class': 'pa200-card' }, [
			E('div', { 'class': 'pa200-card-title' }, [
				E('span', {}, _('System & SMP')),
				badge(_('Cores ') + (sys.cpu_online || '0-1'), 'ok')
			]),
			E('div', { 'class': 'pa200-kpi-val' }, fmtUptime(sys.uptime_sec)),
			E('div', { 'class': 'pa200-kpi-sub' }, [
				_('Kernel ') + (sys.kernel || '-') + ' (' + (sys.arch || 'mips64') + ')',
				E('br'),
				_('Load: ') + (sys.load ? sys.load.join(' ') : '-'),
				E('br'),
				_('Wi-Fi: ') + (sys.wifi_phy0 ? ('phy0 (' + sys.wifi_phy0 + ')') : _('none'))
			])
		]),

		// CPU Utilization (%)
		E('div', { 'class': 'pa200-card' }, [
			E('div', { 'class': 'pa200-card-title' }, [
				E('span', {}, _('CPU Usage')),
				badge(cpuCoreStr, cpuPct >= 90 ? 'crit' : (cpuPct >= 70 ? 'warn' : 'ok'))
			]),
			E('div', { 'class': 'pa200-kpi-val' }, cpuPctStr),
			E('div', { 'class': 'pa200-kpi-sub' },
				_('User ') + Number(cpu.user_pct || 0).toFixed(1) + '% · ' +
				_('Sys ') + Number(cpu.sys_pct || 0).toFixed(1) + '% · ' +
				_('I/O ') + Number(cpu.iowait_pct || 0).toFixed(1) + '%'
			),
			E('div', { 'class': 'pa200-progress ' + cpuBarCls }, [E('div', { 'style': 'width:' + Math.round(cpuPct) + '%' })])
		]),

		// ECC Memory & EDAC
		E('div', { 'class': 'pa200-card' }, [
			E('div', { 'class': 'pa200-card-title' }, [
				E('span', {}, _('ECC DDR3 Memory')),
				badge('EDAC CE=' + (mem.edac_ce != null ? mem.edac_ce : '?') + ' UE=' + (mem.edac_ue != null ? mem.edac_ue : '?'), edacOk ? 'ok' : 'crit')
			]),
			E('div', { 'class': 'pa200-kpi-val' }, fmtMb(mem.avail_kb) + ' free'),
			E('div', { 'class': 'pa200-kpi-sub' }, fmtMb(memUsedKb) + ' / ' + fmtMb(mem.total_kb) + ' (' + memPct + '%)'),
			E('div', { 'class': 'pa200-progress info' }, [E('div', { 'style': 'width:' + memPct + '%' })])
		]),

		// Thermal & Dual-Fan
		E('div', { 'class': 'pa200-card' }, [
			E('div', { 'class': 'pa200-card-title' }, [
				E('span', {}, _('Thermal & Dual-Fan')),
				badge(cpuLvl === 'ok' ? _('Nominal') : (cpuLvl === 'warn' ? _('Warm') : _('Critical')), cpuLvl)
			]),
			E('div', { 'class': 'pa200-kpi-val' }, 'CPU ' + fmtTemp(therm.cpu_mc)),
			E('div', { 'class': 'pa200-kpi-sub' }, [
				dimmText,
				E('br'),
				'FAN2: ' + (fan2.rpm != null ? fan2.rpm + ' RPM' : 'N/A') + ' (' + pwmPct + '%, ' + (fan2.mode || 'auto') + ')',
				E('br'),
				'FAN1: ' + (fan1.rpm != null ? fan1.rpm + ' RPM' : 'N/A') + ' (' + (fan1On ? 'ON' : 'OFF') + ', ' + (fan1.fan1_mode || 'auto') + ')'
			])
		]),

		// Storage & Conntrack
		E('div', { 'class': 'pa200-card' }, [
			E('div', { 'class': 'pa200-card-title' }, [
				E('span', {}, _('SSD & Conntrack')),
				badge(ct.count + ' / ' + ct.max, 'info')
			]),
			E('div', { 'class': 'pa200-kpi-val' }, fmtGb(sys.root_avail_kb) + ' free'),
			E('div', { 'class': 'pa200-kpi-sub' }, [
				_('RootFS: ') + fmtGb(sys.root_used_kb) + ' / ' + fmtGb(sys.root_total_kb) + ' (' + diskPct + '%)',
				E('br'),
				_('RTC: ') + (sys.rtc_date || '-') + ' ' + (sys.rtc_time || '')
			]),
			E('div', { 'class': 'pa200-progress' + (ctPct > 80 ? ' warn' : '') }, [E('div', { 'style': 'width:' + diskPct + '%' })])
		])
	]);
}

function buildInterfacesAndVoltages(hw) {
	const ports = hw.ports || [];
	const portRows = ports.map(function (p) {
		const isUp = p.operstate === 'up';
		return E('tr', { 'class': 'tr' }, [
			E('td', { 'class': 'td' }, E('strong', {}, p.label)),
			E('td', { 'class': 'td' }, p.role),
			E('td', { 'class': 'td' }, badge(isUp ? (p.speed ? p.speed + ' Mb/s' : 'UP') : 'DOWN', isUp ? 'ok' : 'muted')),
			E('td', { 'class': 'td' }, (p.ipv4 && p.ipv4.length) ? p.ipv4.join(', ') : (p.iface === 'br-lan' ? '-' : _('bridge'))),
			E('td', { 'class': 'td' }, E('code', {}, p.mac || '-'))
		]);
	});

	const rails = hw.voltages || [];
	const railNodes = rails.map(function (r) {
		return E('div', { 'class': 'pa200-rail-item' }, [
			E('span', {}, r.label),
			E('strong', {}, (r.mv / 1000).toFixed(2) + ' V')
		]);
	});

	return E('div', { 'class': 'pa200-grid-2' }, [
		E('div', { 'class': 'pa200-card' }, [
			E('div', { 'class': 'pa200-card-title' }, E('span', {}, _('Physical Ports & Bridge'))),
			E('table', { 'class': 'table' }, [
				E('tr', { 'class': 'tr table-titles' }, [
					E('th', { 'class': 'th' }, _('Port')),
					E('th', { 'class': 'th' }, _('Role')),
					E('th', { 'class': 'th' }, _('Link')),
					E('th', { 'class': 'th' }, _('IPv4')),
					E('th', { 'class': 'th' }, _('MAC'))
				])
			].concat(portRows))
		]),
		E('div', { 'class': 'pa200-card' }, [
			E('div', { 'class': 'pa200-card-title' }, E('span', {}, _('W83792G Hardware Voltage Rails'))),
			E('div', { 'class': 'pa200-rails-grid' }, railNodes)
		])
	]);
}

function buildServiceMatrix(svcData, onAction) {
	const services = (svcData && svcData.services) || [];
	const rows = [];
	let lastCat = null;

	services.forEach(function (s) {
		if (s.category !== lastCat) {
			lastCat = s.category;
			rows.push(E('tr', { 'class': 'tr' }, [
				E('td', { 'class': 'td', 'colspan': '4', 'style': 'font-weight:700;opacity:0.8;background:rgba(128,128,128,0.08);' }, s.category)
			]));
		}

		let stateBadge;
		if (!s.installed) {
			stateBadge = badge(_('Not Installed'), 'muted');
		} else if (s.running) {
			stateBadge = badge(_('RUNNING'), 'ok');
		} else {
			stateBadge = badge(_('Standby'), 'muted');
		}

		const bootBadge = s.installed
			? (s.enabled ? badge(_('Autostart'), 'info') : badge(_('Manual'), 'muted'))
			: E('span', {}, '-');

		const actionBtns = [];
		if (s.installed && s.id !== 'firewall') {
			if (!s.running) {
				actionBtns.push(E('button', {
					'class': 'btn cbi-button cbi-button-apply',
					'click': function () { onAction(s.id, 'start'); }
				}, _('Start')));
			} else {
				actionBtns.push(E('button', {
					'class': 'btn cbi-button cbi-button-action',
					'click': function () { onAction(s.id, 'restart'); }
				}, _('Restart')));
				actionBtns.push(E('button', {
					'class': 'btn cbi-button cbi-button-reset',
					'click': function () { onAction(s.id, 'stop'); }
				}, _('Stop')));
			}
		}
		if (s.luci_path) {
			actionBtns.push(E('a', {
				'class': 'btn cbi-button',
				'href': L.url(s.luci_path)
			}, _('Configure')));
		}

		rows.push(E('tr', { 'class': 'tr' }, [
			E('td', { 'class': 'td' }, E('strong', {}, s.name)),
			E('td', { 'class': 'td' }, stateBadge),
			E('td', { 'class': 'td' }, bootBadge),
			E('td', { 'class': 'td' }, E('div', { 'class': 'pa200-svc-actions' }, actionBtns))
		]));
	});

	return E('div', { 'class': 'pa200-card' }, [
		E('div', { 'class': 'pa200-card-title' }, [
			E('span', {}, _('Enterprise Firewall & NGFW/SOC Stack')),
			E('span', {}, _('Live Service Control'))
		]),
		E('table', { 'class': 'table' }, [
			E('tr', { 'class': 'tr table-titles' }, [
				E('th', { 'class': 'th' }, _('Service')),
				E('th', { 'class': 'th' }, _('State')),
				E('th', { 'class': 'th' }, _('Boot')),
				E('th', { 'class': 'th' }, _('Actions'))
			])
		].concat(rows))
	]);
}

return view.extend({
	load: function () {
		return Promise.all([
			callHardwareStatus(),
			callServicesStatus()
		]);
	},

	render: function (data) {
		const self = this;
		const root = E('div', { 'class': 'pa200-wrap' });
		const dynamicBox = E('div', { 'class': 'pa200-wrap' });

		function runSvcAction(svc, action) {
			return callServiceAction(svc, action).then(function (res) {
				if (res && res.ok === false) {
					ui.addNotification(null, E('p', {}, _('Action failed: ') + (res.error || svc)), 'error');
				} else {
					ui.addNotification(null, E('p', {}, _('Service ') + svc + ': ' + action + _(' executed.')), 'info');
				}
				return refresh();
			}).catch(function (err) {
				ui.addNotification(null, E('p', {}, String(err)), 'error');
			});
		}

		function updateContent(hw, svcData) {
			dom.content(dynamicBox, [
				buildBezel(hw || {}),
				buildTopCards(hw || {}, svcData || {}),
				buildInterfacesAndVoltages(hw || {}),
				buildServiceMatrix(svcData || {}, runSvcAction)
			]);
		}

		function refresh() {
			return Promise.all([
				callHardwareStatus(),
				callServicesStatus()
			]).then(function (res) {
				updateContent(res[0], res[1]);
			});
		}

		const header = E('div', { 'class': 'pa200-header-bar' }, [
			E('div', { 'class': 'pa200-title-block' }, [
				E('h2', {}, _('PA-200 Appliance Command Center (v5.0)')),
				E('div', { 'class': 'pa200-subtitle' }, _('Cavium OCTEON II CN6320 · ECC DDR3 · Dual-Fan W83792G · Lattice CPLD · NGFW/SOC Suite'))
			]),
			E('div', { 'class': 'pa200-actions-bar' }, [
				E('button', {
					'class': 'btn cbi-button cbi-button-action',
					'click': function () {
						callIdentifyAppliance(6).then(function () {
							ui.addNotification(null, E('p', {}, _('Blinking front-panel HA Amber LED for 6 seconds.')), 'info');
						});
					}
				}, _('Identify Chassis')),
				E('a', {
					'class': 'btn cbi-button',
					'href': L.url('admin/pa200/ngfw')
				}, _('NGFW / SOC Live')),
				E('a', {
					'class': 'btn cbi-button',
					'href': L.url('admin/pa200/lb')
				}, _('Load Balancer')),
				E('a', {
					'class': 'btn cbi-button',
					'href': L.url('admin/pa200/usb')
				}, _('USB Provisioner')),
				E('a', {
					'class': 'btn cbi-button',
					'href': L.url('admin/containers/list')
				}, _('Containers (LXC)')),
				E('a', {
					'class': 'btn cbi-button',
					'href': L.url('admin/pa200/cooling')
				}, _('Fan Curve'))
			])
		]);

		root.appendChild(E('link', { 'rel': 'stylesheet', 'href': L.resource('pa200/pa200.css') }));
		root.appendChild(header);
		root.appendChild(dynamicBox);

		updateContent(data[0], data[1]);
		poll.add(refresh, 5);

		return root;
	},

	handleSave: null,
	handleSaveApply: null,
	handleReset: null
});
