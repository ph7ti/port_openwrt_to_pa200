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

const callSetLed = rpc.declare({
	object: 'luci.pa200',
	method: 'setLed',
	params: ['led', 'brightness', 'trigger'],
	expect: {}
});

const callIdentifyAppliance = rpc.declare({
	object: 'luci.pa200',
	method: 'identifyAppliance',
	params: ['duration'],
	expect: {}
});

const callServiceAction = rpc.declare({
	object: 'luci.pa200',
	method: 'setServiceAction',
	params: ['service', 'action'],
	expect: {}
});

function badge(text, cls) {
	return E('span', { 'class': 'pa200-badge ' + (cls || 'muted') }, text);
}

function buildLedBezel(hw) {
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

	const defs = [
		{ label: 'PWR', color: pickColor('power') },
		{ label: 'STAT', color: pickColor('status') },
		{ label: 'ALM', color: pickColor('alarm') },
		{ label: 'HA', color: pickColor('ha') },
		{ label: 'TEMP', color: pickColor('temp') },
		{ label: 'FAN', color: pickColor('fan') }
	];

	return E('div', { 'class': 'pa200-bezel' }, [
		E('div', { 'class': 'pa200-bezel-brand' }, [
			E('strong', {}, 'FRONT PANEL CPLD'),
			E('span', {}, 'led_ctrl0=' + ((hw.cpld && hw.cpld.led_ctrl0) || '-') + ' · led_ctrl1=' + ((hw.cpld && hw.cpld.led_ctrl1) || '-'))
		]),
		E('div', { 'class': 'pa200-bezel-leds' }, defs.map(function (d) {
			return E('div', { 'class': 'pa200-led-pill' }, [
				E('div', { 'class': 'pa200-led-dot ' + d.color }),
				E('div', { 'class': 'pa200-led-label' }, d.label)
			]);
		}))
	]);
}

function ledBadgeClass(name) {
	if (name.indexOf(':red:') >= 0) return 'crit';
	if (name.indexOf(':amber:') >= 0) return 'warn';
	return 'ok';
}

function buildLedTable(leds, onSetLed) {
	const rows = (leds || []).map(function (l) {
		const isOn = l.brightness === 1;
		const trigSelect = E('select', {
			'class': 'cbi-input-select',
			'style': 'width:auto;min-width:120px;',
			'change': function (ev) {
				onSetLed(l.name, isOn ? 1 : 0, ev.target.value);
			}
		}, (l.triggers || ['none']).map(function (t) {
			return E('option', { 'value': t, 'selected': t === l.trigger ? 'selected' : null }, t);
		}));

		return E('tr', { 'class': 'tr' }, [
			E('td', { 'class': 'td' }, E('code', {}, l.name)),
			E('td', { 'class': 'td' }, badge(isOn ? _('ON') : _('OFF'), isOn ? ledBadgeClass(l.name) : 'muted')),
			E('td', { 'class': 'td' }, trigSelect),
			E('td', { 'class': 'td' }, E('div', { 'class': 'pa200-svc-actions' }, [
				E('button', {
					'class': 'btn cbi-button ' + (isOn ? 'cbi-button-reset' : 'cbi-button-apply'),
					'click': function () { onSetLed(l.name, isOn ? 0 : 1, 'none'); }
				}, isOn ? _('Turn Off') : _('Turn On'))
			]))
		]);
	});

	return E('div', { 'class': 'pa200-card' }, [
		E('div', { 'class': 'pa200-card-title' }, [
			E('span', {}, _('11 Native CPLD Front-Panel LEDs (/sys/class/leds/pa200:*)')),
			E('span', {}, _('Note: pa200-fancontrol manages FAN/TEMP/ALARM LEDs every poll interval'))
		]),
		E('table', { 'class': 'table' }, [
			E('tr', { 'class': 'tr table-titles' }, [
				E('th', { 'class': 'th' }, _('LED Device')),
				E('th', { 'class': 'th' }, _('State')),
				E('th', { 'class': 'th' }, _('Linux Trigger')),
				E('th', { 'class': 'th' }, _('Manual Control'))
			])
		].concat(rows))
	]);
}

function buildCpldRegs(cpld) {
	const regs = (cpld && cpld.regs) || {};
	const items = Object.keys(regs).map(function (k) {
		return E('div', { 'class': 'pa200-rail-item' }, [
			E('span', {}, k),
			E('code', {}, regs[k])
		]);
	});

	return E('div', { 'class': 'pa200-card' }, [
		E('div', { 'class': 'pa200-card-title' }, [
			E('span', {}, _('Lattice LCMXO640C CPLD Register Snapshot (Bootbus CS2 @ 0x1b040000)')),
			E('span', {}, 'RO Telemetry')
		]),
		E('div', { 'class': 'pa200-rails-grid' }, items)
	]);
}

return view.extend({
	load: function () {
		return callHardwareStatus();
	},

	render: function (hw) {
		const root = E('div', { 'class': 'pa200-wrap' });
		const bodyBox = E('div', { 'class': 'pa200-wrap' });

		function refresh() {
			return callHardwareStatus().then(update);
		}

		function onSetLed(led, brightness, trigger) {
			return callSetLed(led, brightness, trigger).then(function (res) {
				if (res && res.ok === false) {
					ui.addNotification(null, E('p', {}, res.error || _('Failed to set LED')), 'error');
				}
				return refresh();
			});
		}

		function update(data) {
			data = data || {};
			dom.content(bodyBox, [
				buildLedBezel(data),
				buildLedTable(data.leds || [], onSetLed),
				buildCpldRegs(data.cpld || {})
			]);
		}

		root.appendChild(E('link', { 'rel': 'stylesheet', 'href': L.resource('pa200/pa200.css') }));
		root.appendChild(E('div', { 'class': 'pa200-header-bar' }, [
			E('div', { 'class': 'pa200-title-block' }, [
				E('h2', {}, _('PA-200 Front-Panel LEDs & CPLD')),
				E('div', { 'class': 'pa200-subtitle' }, _('Direct control of the 11 Lattice LCMXO640C CPLD LEDs and hardware register inspection'))
			]),
			E('div', { 'class': 'pa200-actions-bar' }, [
				E('button', {
					'class': 'btn cbi-button cbi-button-action',
					'click': function () {
						callIdentifyAppliance(6).then(function () {
							ui.addNotification(null, E('p', {}, _('Blinking HA Amber LED for 6 seconds.')), 'info');
							refresh();
						});
					}
				}, _('Identify Chassis (6s)')),
				E('button', {
					'class': 'btn cbi-button cbi-button-apply',
					'click': function () {
						Promise.all([
							callSetLed('pa200:green:status', 1, 'default-on'),
							callSetLed('pa200:amber:status', 0, 'none'),
							callSetLed('pa200:green:ha', 0, 'none'),
							callSetLed('pa200:amber:ha', 0, 'none'),
							callServiceAction('pa200-fancontrol', 'restart')
						]).then(function () {
							ui.addNotification(null, E('p', {}, _('Restored standard health LED state.')), 'info');
							refresh();
						});
					}
				}, _('Restore Health LEDs'))
			])
		]));
		root.appendChild(bodyBox);

		update(hw);
		poll.add(refresh, 5);

		return root;
	},

	handleSave: null,
	handleSaveApply: null,
	handleReset: null
});
