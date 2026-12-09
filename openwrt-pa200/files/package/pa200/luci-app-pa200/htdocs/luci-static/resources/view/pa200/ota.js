'use strict';
'require view';
'require rpc';
'require poll';
'require ui';
'require dom';

const callOtaStatus = rpc.declare({
	object: 'luci.pa200',
	method: 'getOtaStatus',
	expect: {}
});

const callOtaCheck = rpc.declare({
	object: 'luci.pa200',
	method: 'checkOtaUpdate',
	expect: {}
});

const callOtaUpgrade = rpc.declare({
	object: 'luci.pa200',
	method: 'runOtaUpgrade',
	params: ['keep_config'],
	expect: {}
});

const callOtaSaveConfig = rpc.declare({
	object: 'luci.pa200',
	method: 'saveOtaConfig',
	params: ['enabled', 'auto_apply', 'keep_config', 'check_hour'],
	expect: {}
});

function badge(text, cls) {
	return E('span', { 'class': 'pa200-badge ' + (cls || 'muted') }, text);
}

function fmtSize(bytes) {
	bytes = Number(bytes || 0);
	if (!bytes) return '-';
	return (bytes / (1024 * 1024)).toFixed(1) + ' MB';
}

return view.extend({
	load: function () {
		return callOtaStatus();
	},

	render: function (initData) {
		let ota = initData || {};

		const statusBadge = E('span', {});
		const infoGrid = E('div', { 'class': 'pa200-kv-grid' });
		const notesBox = E('div', {});
		const logStatusBadge = E('span', {});
		const logPre = E('pre', { 'class': 'pa200-pre', 'style': 'min-height:130px;max-height:300px;overflow:auto;' },
			_('No online update activity yet.'));

		const keepCfgCheck = E('input', { 'type': 'checkbox', 'checked': (ota.config && ota.config.keep_config !== 0) ? 'checked' : null });
		const upgradeBtn = E('button', {
			'type': 'button',
			'class': 'btn cbi-button cbi-button-apply',
			'disabled': true,
			'click': function () {
				const keep = keepCfgCheck.checked ? 1 : 0;
				ui.showModal(_('Confirm Online Firmware Update'), [
					E('p', {}, [
						_('Download and flash '),
						E('strong', {}, 'v' + (ota.latest_version || '?')),
						_(' from GitHub Releases? The SHA-256 checksum will be verified before flashing and the PA-200 will reboot automatically.')
					]),
					E('p', { 'style': 'opacity:0.85;' }, keep
						? _('Current configuration files will be preserved across the upgrade.')
						: _('WARNING: Configuration will be reset to factory defaults!')),
					E('div', { 'class': 'right' }, [
						E('button', { 'class': 'btn cbi-button', 'click': ui.hideModal }, _('Cancel')),
						' ',
						E('button', {
							'class': 'btn cbi-button cbi-button-apply',
							'click': function () {
								ui.hideModal();
								upgradeBtn.disabled = true;
								callOtaUpgrade(keep).then(function (res) {
									if (res && res.ok) {
										ui.addNotification(null, E('p', {}, _('Online firmware download & verification started. Do not power off the PA-200.')), 'info');
										refreshStatus();
									} else {
										upgradeBtn.disabled = false;
										ui.addNotification(null, E('p', {}, (res && res.error) || _('Failed to start online upgrade')), 'error');
									}
								}).catch(function (err) {
									upgradeBtn.disabled = false;
									ui.addNotification(null, E('p', {}, String(err)), 'error');
								});
							}
						}, _('Download & Install Now'))
					])
				]);
			}
		}, _('Download & Install Update'));

		const checkBtn = E('button', {
			'type': 'button',
			'class': 'btn cbi-button cbi-button-action',
			'click': function () {
				checkBtn.disabled = true;
				checkBtn.textContent = _('Checking...');
				callOtaCheck().then(function (res) {
					checkBtn.disabled = false;
					checkBtn.textContent = _('Check Now');
					if (res && res.ok) {
						ui.addNotification(null, E('p', {}, res.update_available
							? _('New firmware version available: v') + res.latest_version
							: _('Your PA-200 is up to date!')), 'info');
					} else {
						ui.addNotification(null, E('p', {}, (res && res.error) || _('Update check failed')), 'error');
					}
					return refreshStatus();
				}).catch(function (err) {
					checkBtn.disabled = false;
					checkBtn.textContent = _('Check Now');
					ui.addNotification(null, E('p', {}, String(err)), 'error');
				});
			}
		}, _('Check Now'));

		function renderState(data) {
			ota = data || {};
			const active = !!(ota.upgrade && ota.upgrade.active);
			const stText = (ota.upgrade && ota.upgrade.state) || 'idle';

			if (ota.update_available) {
				dom.content(statusBadge, badge(_('Update Available: v') + ota.latest_version, 'warn'));
			} else if (ota.ok) {
				dom.content(statusBadge, badge(_('Up to Date'), 'ok'));
			} else {
				dom.content(statusBadge, badge(_('Not Checked'), 'muted'));
			}

			dom.content(infoGrid, [
				E('div', { 'class': 'pa200-kv' }, [E('span', {}, _('Installed Version')), E('strong', {}, 'v' + (ota.current_version || '5.2.0'))]),
				E('div', { 'class': 'pa200-kv' }, [E('span', {}, _('Latest GitHub Release')), E('strong', {}, ota.latest_version ? ('v' + ota.latest_version) : '-')]),
				E('div', { 'class': 'pa200-kv' }, [E('span', {}, _('Last Checked')), E('strong', {}, ota.checked_at || _('Never'))]),
				E('div', { 'class': 'pa200-kv' }, [E('span', {}, _('Firmware Asset')), E('strong', {}, ota.firmware_name ? (ota.firmware_name + ' (' + fmtSize(ota.firmware_size) + ')') : '-')]),
				E('div', { 'class': 'pa200-kv' }, [E('span', {}, _('SHA-256 Verification')), E('strong', {}, ota.sha256_url ? _('Enabled (SHA256SUMS)') : _('sysupgrade -T only'))]),
				E('div', { 'class': 'pa200-kv' }, [E('span', {}, _('Free Staging Space (/tmp)')), E('strong', {}, (ota.free_tmp_mb || 0) + ' MB')])
			]);

			upgradeBtn.disabled = !(ota.update_available && ota.firmware_url && !active);

			if (ota.notes) {
				dom.content(notesBox, [
					E('div', { 'class': 'pa200-card-title', 'style': 'margin-top:0.5rem;' }, [
						E('span', {}, _('Release Notes (') + (ota.release_name || ('v' + ota.latest_version)) + ')'),
						ota.html_url ? E('a', { 'href': ota.html_url, 'target': '_blank', 'rel': 'noopener', 'class': 'btn cbi-button' }, _('View on GitHub')) : ''
					]),
					E('pre', { 'class': 'pa200-pre', 'style': 'max-height:240px;overflow:auto;white-space:pre-wrap;' }, ota.notes)
				]);
			} else if (ota.error) {
				dom.content(notesBox, E('div', { 'class': 'alert-message warning', 'style': 'margin-top:0.75rem;' }, ota.error));
			} else {
				dom.content(notesBox, '');
			}

			const lcls = active ? 'warn' : (String(stText).indexOf('error:') === 0 ? 'crit' : 'muted');
			dom.content(logStatusBadge, badge(active ? _('UPDATING') : stText, lcls));
			if (ota.upgrade && ota.upgrade.log) {
				logPre.textContent = ota.upgrade.log;
				logPre.scrollTop = logPre.scrollHeight;
			}
		}

		function refreshStatus() {
			return callOtaStatus().then(renderState);
		}

		const cfg = ota.config || {};
		const enabledCheck = E('input', { 'type': 'checkbox', 'checked': cfg.enabled !== 0 ? 'checked' : null });
		const autoApplyCheck = E('input', { 'type': 'checkbox', 'checked': cfg.auto_apply === 1 ? 'checked' : null });
		const hourSel = E('select', { 'class': 'cbi-input-select' }, Array.from({ length: 24 }, function (_, h) {
			return E('option', { 'value': String(h), 'selected': Number(cfg.check_hour || 4) === h ? 'selected' : null },
				(h < 10 ? '0' : '') + h + ':00');
		}));

		const saveSchedBtn = E('button', {
			'type': 'button',
			'class': 'btn cbi-button cbi-button-save',
			'click': function () {
				saveSchedBtn.disabled = true;
				callOtaSaveConfig(
					enabledCheck.checked ? 1 : 0,
					autoApplyCheck.checked ? 1 : 0,
					keepCfgCheck.checked ? 1 : 0,
					Number(hourSel.value || 4)
				).then(function (res) {
					saveSchedBtn.disabled = false;
					if (res && res.ok) {
						ui.addNotification(null, E('p', {}, _('Online update schedule saved (cron updated).')), 'info');
					} else {
						ui.addNotification(null, E('p', {}, (res && res.error) || _('Failed to save schedule')), 'error');
					}
				}).catch(function (err) {
					saveSchedBtn.disabled = false;
					ui.addNotification(null, E('p', {}, String(err)), 'error');
				});
			}
		}, _('Save Schedule'));

		const root = E('div', { 'class': 'pa200-wrap' }, [
			E('link', { 'rel': 'stylesheet', 'href': L.resource('pa200/pa200.css') }),
			E('div', { 'class': 'pa200-header-bar' }, [
				E('div', { 'class': 'pa200-title-block' }, [
					E('h2', {}, _('PA-200 Online Firmware Update (OTA)')),
					E('div', { 'class': 'pa200-subtitle' }, _('Automatic 24-hour GitHub Release checker with SHA-256 verification and safe sysupgrade'))
				]),
				E('div', { 'class': 'pa200-actions-bar' }, [
					statusBadge,
					checkBtn
				])
			]),
			E('div', { 'class': 'pa200-card' }, [
				E('div', { 'class': 'pa200-card-title' }, [E('span', {}, _('Firmware Status'))]),
				infoGrid,
				E('div', { 'class': 'pa200-actions-bar', 'style': 'margin-top:0.9rem;justify-content:space-between;flex-wrap:wrap;gap:0.6rem;' }, [
					E('label', { 'style': 'display:inline-flex;align-items:center;gap:0.45rem;' }, [
						keepCfgCheck,
						_('Preserve configuration files during upgrade')
					]),
					upgradeBtn
				]),
				notesBox
			]),
			E('div', { 'class': 'pa200-card' }, [
				E('div', { 'class': 'pa200-card-title' }, [E('span', {}, _('24-Hour Automatic Check Schedule'))]),
				E('div', { 'style': 'display:flex;flex-direction:column;gap:0.65rem;' }, [
					E('label', { 'style': 'display:inline-flex;align-items:center;gap:0.45rem;' }, [
						enabledCheck,
						_('Check GitHub Releases automatically every 24 hours')
					]),
					E('label', { 'style': 'display:inline-flex;align-items:center;gap:0.45rem;' }, [
						autoApplyCheck,
						_('Automatically download & flash updates unattended (reboots appliance automatically — use with caution)')
					]),
					E('div', { 'style': 'display:flex;align-items:center;gap:0.6rem;flex-wrap:wrap;' }, [
						E('span', {}, _('Daily check time (UTC):')),
						hourSel,
						saveSchedBtn
					])
				])
			]),
			E('div', { 'class': 'pa200-card' }, [
				E('div', { 'class': 'pa200-card-title' }, [
					E('span', {}, _('Live Update Log (/tmp/pa200-ota.log)')),
					logStatusBadge
				]),
				logPre
			])
		]);

		renderState(ota);
		poll.add(refreshStatus, 4);
		return root;
	},

	handleSave: null,
	handleSaveApply: null,
	handleReset: null
});
