'use strict';
'require view';
'require form';
'require uci';
'require rpc';
'require poll';
'require dom';

const callHardwareStatus = rpc.declare({
	object: 'luci.pa200',
	method: 'getHardwareStatus',
	expect: {}
});

function fmtTemp(mc) {
	if (mc == null) return _('N/A');
	return (mc / 1000).toFixed(1) + ' °C';
}

function renderLiveStrip(hw) {
	const therm = (hw && hw.thermals) || {};
	const fans = (hw && hw.fans) || {};
	const fan2 = fans.fan2 || {};
	const fan1 = fans.fan1 || {};
	const dimms = therm.dimms || [];
	const pwmPct = fan2.pwm != null ? Math.round((fan2.pwm / 240) * 100) : 0;
	const fan1Active = (fan1.rpm || 0) >= 500 || (fan1.pwm || 0) > 0;

	return E('div', { 'class': 'pa200-grid', 'style': 'margin-bottom: 1rem;' }, [
		E('div', { 'class': 'pa200-card' }, [
			E('div', { 'class': 'pa200-card-title' }, E('span', {}, _('CPU & DIMM Temperatures'))),
			E('div', { 'class': 'pa200-kpi-val' }, 'CPU: ' + fmtTemp(therm.cpu_mc)),
			E('div', { 'class': 'pa200-kpi-sub' }, dimms.length
				? dimms.map(function (d) { return d.label + ': ' + fmtTemp(d.temp_mc); }).join(' · ')
				: _('No jc42 DIMM sensors detected'))
		]),
		E('div', { 'class': 'pa200-card' }, [
			E('div', { 'class': 'pa200-card-title' }, [
				E('span', {}, _('FAN2 (Primary Q10 PWM)')),
				E('span', { 'class': 'pa200-badge ok' }, (fan2.mode || 'auto').toUpperCase())
			]),
			E('div', { 'class': 'pa200-kpi-val' }, (fan2.rpm != null ? fan2.rpm : 'N/A') + ' RPM'),
			E('div', { 'class': 'pa200-kpi-sub' }, 'PWM2 = ' + (fan2.pwm != null ? fan2.pwm : '?') + ' / 240 (' + pwmPct + '%)')
		]),
		E('div', { 'class': 'pa200-card' }, [
			E('div', { 'class': 'pa200-card-title' }, [
				E('span', {}, _('FAN1 (Auxiliary Q23 DC)')),
				E('span', { 'class': 'pa200-badge ' + (fan1Active ? 'info' : 'muted') }, fan1Active ? _('ON') : _('OFF'))
			]),
			E('div', { 'class': 'pa200-kpi-val' }, (fan1.rpm != null ? fan1.rpm : 'N/A') + ' RPM'),
			E('div', { 'class': 'pa200-kpi-sub' }, _('Policy: ') + (fan1.fan1_mode || 'auto') + _(' (boost >= ') + (fan1.fan1_on_temp || 55) + ' °C)')
		])
	]);
}

return view.extend({
	load: function () {
		return Promise.all([
			callHardwareStatus(),
			uci.load('pa200_fan')
		]);
	},

	render: function (data) {
		const hw = data[0] || {};
		const liveBox = E('div', {});

		let m, s, o;

		m = new form.Map('pa200_fan', _('PA-200 Thermal & Dual-Fan Control'),
			_('Configures the pa200-fancontrol daemon driving Winbond W83792G PWM2 (primary chassis fan, low-frequency ~23 Hz quirk) and PWM1/DC (auxiliary FAN1 header near DIMM J10), plus jc42 DDR3 DIMM thermal weighting.'));

		s = m.section(form.NamedSection, 'main', 'fan', _('Primary Fan (FAN2) & Thermal Curve'));
		s.anonymous = false;
		s.addremove = false;

		s.tab('general', _('General & Curve'));
		s.tab('thresholds', _('Temperature Thresholds'));
		s.tab('fan1', _('Auxiliary Fan (FAN1)'));

		o = s.taboption('general', form.Flag, 'enabled', _('Enable Fan Control Daemon'),
			_('When disabled, W83792G reverts to fail-safe 100% fan speed.'));
		o.default = '1';
		o.rmempty = false;

		o = s.taboption('general', form.ListValue, 'mode', _('FAN2 Cooling Profile'),
			_('Auto follows the stepped temperature curve with hysteresis; Quiet holds minimum PWM until High/Critical; Full locks 100% speed.'));
		o.value('auto', _('Auto (Stepped Thermal Curve)'));
		o.value('quiet', _('Quiet (Low-RPM Priority)'));
		o.value('full', _('Full (100% Maximum Cooling)'));
		o.default = 'auto';

		o = s.taboption('general', form.Value, 'pwm_min', _('Minimum Idle PWM (16–240)'),
			_('Minimum PWM duty for Level 0 (~2,720 RPM at 16). Never set below 16 to avoid fan stall.'));
		o.datatype = 'range(16,240)';
		o.default = '16';

		o = s.taboption('general', form.Value, 'poll_interval', _('Poll Interval (seconds)'),
			_('How often temperatures, fan RPM, and CPLD health LEDs are updated.'));
		o.datatype = 'range(1,60)';
		o.default = '5';

		o = s.taboption('general', form.Value, 'hysteresis', _('Hysteresis (°C)'),
			_('Margin below threshold required before stepping fan speed down.'));
		o.datatype = 'range(1,10)';
		o.default = '2';

		o = s.taboption('general', form.Value, 'dimm_offset', _('DIMM Thermal Offset (°C)'),
			_('Offset added to DDR3 jc42 sensor temperatures when computing effective thermal load.'));
		o.datatype = 'range(0,25)';
		o.default = '6';

		// Thresholds tab
		o = s.taboption('thresholds', form.Value, 'temp_low', _('Level 1 — Low (°C)'),
			_('Steps FAN2 from idle PWM_MIN to PWM 32.'));
		o.datatype = 'range(30,90)';
		o.default = '53';

		o = s.taboption('thresholds', form.Value, 'temp_warm', _('Level 2 — Warm (°C)'),
			_('Steps FAN2 to PWM 64.'));
		o.datatype = 'range(35,95)';
		o.default = '57';

		o = s.taboption('thresholds', form.Value, 'temp_med', _('Level 3 — Medium (°C)'),
			_('Steps FAN2 to PWM 112.'));
		o.datatype = 'range(40,95)';
		o.default = '61';

		o = s.taboption('thresholds', form.Value, 'temp_high', _('Level 4 — High (°C)'),
			_('Steps FAN2 to PWM 160 and turns front-panel TEMP LED amber.'));
		o.datatype = 'range(45,100)';
		o.default = '65';

		o = s.taboption('thresholds', form.Value, 'temp_crit', _('Level 5 — Critical (°C)'),
			_('Forces 100% PWM (240), enables FAN1 fail-safe, and lights red ALARM LED.'));
		o.datatype = 'range(50,105)';
		o.default = '69';

		// Auxiliary FAN1 tab
		o = s.taboption('fan1', form.ListValue, 'fan1_mode', _('FAN1 (Q23 DC Header) Mode'),
			_('Controls the secondary 3-pin fan header next to DDR3 slot J10 (operates in DC mode: ON ~4,100–4,400 RPM or OFF).'));
		o.value('auto', _('Auto (Thermal Boost >= Threshold)'));
		o.value('always', _('Always On (Continuous Dual-Fan)'));
		o.value('off', _('Off (Emergency Fail-Safe at Critical Temp Only)'));
		o.default = 'auto';

		o = s.taboption('fan1', form.Value, 'fan1_on_temp', _('FAN1 Auto Activation Temp (°C)'),
			_('Effective temperature at which FAN1 turns ON when fan1_mode is Auto.'));
		o.datatype = 'range(35,95)';
		o.default = '55';

		return m.render().then(function (mapEl) {
			const wrap = E('div', { 'class': 'pa200-wrap' }, [
				E('link', { 'rel': 'stylesheet', 'href': L.resource('pa200/pa200.css') }),
				liveBox,
				mapEl
			]);

			dom.content(liveBox, renderLiveStrip(hw));
			poll.add(function () {
				return callHardwareStatus().then(function (res) {
					dom.content(liveBox, renderLiveStrip(res));
				});
			}, 5);

			return wrap;
		});
	}
});
