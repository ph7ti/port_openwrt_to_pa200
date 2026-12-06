'use strict';
'require view';
'require rpc';
'require ui';
'require dom';

const callLxcOverview = rpc.declare({
	object: 'luci.pa200',
	method: 'getLxcOverview',
	expect: {}
});

const callLxcCheckConfig = rpc.declare({
	object: 'luci.pa200',
	method: 'getLxcCheckConfig',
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

function fmtGb(mb) {
	mb = Number(mb || 0);
	if (mb >= 1024) return (mb / 1024).toFixed(2) + ' GiB';
	return mb + ' MiB';
}

return view.extend({
	load: function () {
		return Promise.all([
			callLxcOverview(),
			callLxcCheckConfig()
		]);
	},

	render: function (data) {
		const ov = data[0] || {};
		const chk = data[1] || {};
		const chkPre = E('pre', { 'class': 'pa200-pre', 'style': 'max-height:360px;' }, chk.output || _('lxc-checkconfig output unavailable.'));

		function toggleTtyd(action) {
			return callServiceAction('ttyd', action).then(function (res) {
				if (res && res.ok) {
					ui.addNotification(null, E('p', {}, 'ttyd: ' + action + _(' executed.')), 'info');
					window.location.reload();
				} else {
					ui.addNotification(null, E('p', {}, (res && res.error) || _('Failed to control ttyd')), 'error');
				}
			});
		}

		return E('div', { 'class': 'pa200-wrap' }, [
			E('link', { 'rel': 'stylesheet', 'href': L.resource('pa200/pa200.css') }),
			E('div', { 'class': 'pa200-header-bar' }, [
				E('div', { 'class': 'pa200-title-block' }, [
					E('h2', {}, _('LXC Host Settings, Kernel Check & Web Console')),
					E('div', { 'class': 'pa200-subtitle' }, _('Storage telemetry, ttyd Web Terminal (LAN-only), and live lxc-checkconfig kernel verification'))
				]),
				E('div', { 'class': 'pa200-actions-bar' }, [
					E('a', { 'class': 'btn cbi-button cbi-button-apply', 'href': L.url('admin/services/ttyd/ttyd') }, _('Open Web Terminal')),
					E('a', { 'class': 'btn cbi-button', 'href': L.url('admin/services/ttyd/config') }, _('ttyd Config'))
				])
			]),
			E('div', { 'class': 'pa200-grid-2' }, [
				E('div', { 'class': 'pa200-card' }, [
					E('div', { 'class': 'pa200-card-title' }, [
						E('span', {}, _('Host LXC Environment')),
						badge(ov.installed ? _('Installed') : _('Not Installed'), ov.installed ? 'ok' : 'crit')
					]),
					E('div', { 'class': 'pa200-kpi-sub' }, [
						_('Container Storage Path: '), E('code', {}, ov.lxc_path || '/srv/lxc'), E('br'),
						_('Disk Free / Total: '), E('strong', {}, fmtGb(ov.storage_avail_mb) + ' / ' + fmtGb(ov.storage_total_mb)), E('br'),
						_('Available Host Bridges: '), E('code', {}, (ov.bridges || ['br-lan']).join(', ')), E('br'),
						_('Boot Autostart (lxc-auto): '), badge(ov.lxc_auto_enabled ? _('Enabled') : _('Disabled'), ov.lxc_auto_enabled ? 'ok' : 'muted'), E('br'),
						_('Supported ABIs: '), badge('mips64 (n64)', 'info'), ' ', badge('mips (32-bit O32)', 'info')
					])
				]),
				E('div', { 'class': 'pa200-card' }, [
					E('div', { 'class': 'pa200-card-title' }, [
						E('span', {}, _('Interactive Web Terminal (ttyd)')),
						badge(ov.ttyd_running ? _('RUNNING') : _('Stopped'), ov.ttyd_running ? 'ok' : 'muted')
					]),
					E('div', { 'class': 'pa200-kpi-sub' }, _('Bound strictly to @lan with /bin/login authentication. Use it from any browser (including mobile) to enter containers:')),
					E('pre', { 'class': 'pa200-pre' }, 'lxc-ls -f\nlxc-attach -n <container-name>'),
					E('div', { 'class': 'pa200-actions-bar', 'style': 'margin-top:0.4rem;' }, [
						E('a', { 'class': 'btn cbi-button cbi-button-apply', 'href': L.url('admin/services/ttyd/ttyd') }, _('Launch Terminal')),
						ov.ttyd_running
							? E('button', { 'class': 'btn cbi-button cbi-button-reset', 'click': function () { toggleTtyd('stop'); } }, _('Stop ttyd'))
							: E('button', { 'class': 'btn cbi-button cbi-button-action', 'click': function () { toggleTtyd('start'); } }, _('Start ttyd'))
					])
				])
			]),
			E('div', { 'class': 'pa200-card' }, [
				E('div', { 'class': 'pa200-card-title' }, [
					E('span', {}, _('Kernel Container Support Verification (lxc-checkconfig)')),
					E('button', {
						'class': 'btn cbi-button',
						'click': function () {
							callLxcCheckConfig().then(function (res) {
								chkPre.textContent = (res && res.output) || _('Failed to run lxc-checkconfig');
							});
						}
					}, _('Re-check'))
				]),
				chkPre
			])
		]);
	},

	handleSave: null,
	handleSaveApply: null,
	handleReset: null
});
