'use strict';
'require view';
'require form';
'require uci';
'require rpc';
'require ui';
'require dom';

const callUsbStatus = rpc.declare({
	object: 'luci.pa200',
	method: 'getUsbStatus',
	expect: {}
});

const callRunUsbAction = rpc.declare({
	object: 'luci.pa200',
	method: 'runUsbAction',
	params: ['device', 'action'],
	expect: {}
});

const callUsbActionStatus = rpc.declare({
	object: 'luci.pa200',
	method: 'getUsbActionStatus',
	expect: {}
});

function badge(text, cls) {
	return E('span', { 'class': 'pa200-badge ' + (cls || 'muted') }, text);
}

function fmtSize(mb) {
	mb = Number(mb || 0);
	if (mb >= 1024) return (mb / 1024).toFixed(1) + ' GiB';
	return mb + ' MiB';
}

function buildDeviceCards(data, onAction) {
	const devs = (data && data.devices) || [];
	if (!devs.length) {
		return E('div', { 'class': 'pa200-card' }, [
			E('div', { 'class': 'pa200-card-title' }, [
				E('span', {}, _('Attached USB Storage')),
				badge(_('No USB Drive Detected'), 'muted')
			]),
			E('div', { 'class': 'pa200-kpi-sub' }, [
				_('Insert a FAT32, exFAT, or ext4 USB flash drive prepared with '),
				E('code', {}, 'make usb-prep DEV=/dev/sdX'),
				_(' and click Scan USB Drives.')
			])
		]);
	}

	return E('div', { 'class': 'pa200-grid' }, devs.map(function (d) {
		const btns = [];

		if (d.sysupgrade_file) {
			btns.push(E('button', {
				'class': 'btn cbi-button cbi-button-action',
				'click': function () { onAction(d.device, 'verify'); }
			}, _('Verify SHA256')));
			btns.push(E('button', {
				'class': 'btn cbi-button cbi-button-apply',
				'click': function () {
					if (window.confirm(_('Flash OpenWrt sysupgrade from ') + d.device + _(' (keeping settings)? The PA-200 will reboot automatically.'))) {
						onAction(d.device, 'upgrade_keep');
					}
				}
			}, _('Upgrade (Keep Config)')));
			btns.push(E('button', {
				'class': 'btn cbi-button cbi-button-reset',
				'click': function () {
					if (window.confirm(_('Flash CLEAN OpenWrt sysupgrade from ') + d.device + _(' (RESETTING all settings)?'))) {
						onAction(d.device, 'upgrade_clean');
					}
				}
			}, _('Clean Flash (Reset)')));
		}

		btns.push(E('button', {
			'class': 'btn cbi-button',
			'click': function () { onAction(d.device, 'backup'); }
		}, _('Backup Config to USB')));

		return E('div', { 'class': 'pa200-card' }, [
			E('div', { 'class': 'pa200-card-title' }, [
				E('span', {}, d.device + ' — ' + (d.vendor || 'USB') + ' ' + (d.model || '')),
				badge(fmtSize(d.size_mb), 'info')
			]),
			E('div', { 'class': 'pa200-actions-bar' }, [
				d.sysupgrade_file ? badge(_('Sysupgrade Ready'), 'ok') : badge(_('No Sysupgrade Archive'), 'muted'),
				d.has_sha256 ? badge('SHA256SUMS', 'ok') : badge(_('No SHA256SUMS'), 'warn'),
				d.install_ready ? badge(_('TFTP/Full Install Ready'), 'info') : E('span', {}),
				d.has_auto_trigger ? badge('AUTO_FLASH_YES', 'warn') : E('span', {})
			]),
			E('div', { 'class': 'pa200-kpi-sub' }, [
				d.sysupgrade_file ? (_('Image: ') + d.sysupgrade_file) : _('No PA-200 sysupgrade image in /pa200-update/'),
				E('br'),
				_('Backups on USB: ') + ((d.backups && d.backups.length) ? d.backups.join(', ') : _('none'))
			]),
			E('div', { 'class': 'pa200-actions-bar', 'style': 'margin-top:0.35rem;' }, btns)
		]);
	}));
}

return view.extend({
	load: function () {
		return Promise.all([
			callUsbStatus(),
			uci.load('pa200_usb')
		]);
	},

	render: function (data) {
		const initialStatus = data[0] || {};
		const devsBox = E('div', {});
		const resultBox = E('div', {});

		let m, s, o;

		m = new form.Map('pa200_usb', _('USB Auto-Provisioner Settings'),
			_('Controls headless zero-touch USB firmware provisioning when a USB drive containing /pa200-update/AUTO_FLASH_YES + valid SHA256SUMS is inserted.'));

		s = m.section(form.NamedSection, 'main', 'usb', _('Zero-Touch Hotplug Policy'));
		s.anonymous = false;
		s.addremove = false;

		o = s.option(form.Flag, 'auto_flash', _('Enable Zero-Touch USB Auto-Flash'),
			_('Only triggers if the explicit trigger file (AUTO_FLASH_YES) AND a valid SHA256SUMS match are present on the USB drive.'));
		o.default = '1';
		o.rmempty = false;

		o = s.option(form.Flag, 'preserve_config', _('Preserve Settings During Auto-Flash'),
			_('Keep existing OpenWrt configuration unless a CLEAN_RESET marker file is also present on the USB drive.'));
		o.default = '1';
		o.rmempty = false;

		o = s.option(form.Flag, 'require_sha256', _('Require SHA256SUMS Verification'),
			_('Strongly recommended: rejects unverified firmware archives during USB upgrades.'));
		o.default = '1';
		o.rmempty = false;

		o = s.option(form.Value, 'update_dir', _('USB Update Directory'));
		o.default = 'pa200-update';

		o = s.option(form.Value, 'trigger_file', _('Zero-Touch Trigger Filename'));
		o.default = 'AUTO_FLASH_YES';

		function refresh() {
			return callUsbStatus().then(function (st) {
				dom.content(devsBox, buildDeviceCards(st, runAction));
			});
		}

		let pollTimer = null;

		function stopActionPoll() {
			if (pollTimer) {
				window.clearInterval(pollTimer);
				pollTimer = null;
			}
		}

		function pollUsbAction(dev, action) {
			stopActionPoll();
			pollTimer = window.setInterval(function () {
				callUsbActionStatus().then(function (st) {
					if (!st) return;
					if (st.active) {
						dom.content(resultBox, E('div', { 'class': 'alert-message' },
							_('USB operation in progress (') + action + ' on ' + dev + ')...'));
						return;
					}
					stopActionPoll();
					const msg = (st.log || '').trim();
					if (String(st.state || '').indexOf('done:') === 0) {
						dom.content(resultBox, E('div', { 'class': 'alert-message' }, msg || _('USB operation completed successfully.')));
						ui.addNotification(null, E('p', {}, msg || _('USB action completed.')), 'info');
					} else {
						const err = msg || _('USB action failed.');
						dom.content(resultBox, E('div', { 'class': 'alert-message warning' }, err));
						ui.addNotification(null, E('p', {}, err), 'error');
					}
					refresh();
				}).catch(function () {
					// Transient network drop (e.g., during sysupgrade reboot) — ignore
				});
			}, 1500);
		}

		function runAction(dev, action) {
			dom.content(resultBox, E('div', { 'class': 'alert-message' }, _('Starting USB operation (') + action + ') on ' + dev + '...'));
			return callRunUsbAction(dev, action).then(function (res) {
				if (res && res.ok && res.async) {
					dom.content(resultBox, E('div', { 'class': 'alert-message' }, res.message || (_('Running ') + action + ' on ' + dev + '...')));
					pollUsbAction(dev, action);
					return;
				}
				if (res && res.ok) {
					dom.content(resultBox, E('div', { 'class': 'alert-message' }, res.message || _('Completed successfully.')));
					ui.addNotification(null, E('p', {}, res.message || _('USB action completed.')), 'info');
				} else {
					const err = (res && res.error) || _('USB action failed.');
					dom.content(resultBox, E('div', { 'class': 'alert-message warning' }, err));
					ui.addNotification(null, E('p', {}, err), 'error');
				}
				return refresh();
			}).catch(function (err) {
				dom.content(resultBox, E('div', { 'class': 'alert-message warning' }, String(err)));
			});
		}

		return m.render().then(function (mapEl) {
			const root = E('div', { 'class': 'pa200-wrap' }, [
				E('link', { 'rel': 'stylesheet', 'href': L.resource('pa200/pa200.css') }),
				E('div', { 'class': 'pa200-header-bar' }, [
					E('div', { 'class': 'pa200-title-block' }, [
						E('h2', {}, _('PA-200 USB Provisioner & Offline Updater')),
						E('div', { 'class': 'pa200-subtitle' }, _('Upgrade firmware, verify SHA256 checksums, or back up configs directly via USB without opening the chassis'))
					]),
					E('div', { 'class': 'pa200-actions-bar' }, [
						E('button', {
							'class': 'btn cbi-button cbi-button-action',
							'click': refresh
						}, _('Scan USB Drives'))
					])
				]),
				resultBox,
				devsBox,
				E('div', { 'class': 'pa200-card' }, [
					E('div', { 'class': 'pa200-card-title' }, E('span', {}, _('No-Disassembly Fresh Install (TFTP + USB)'))),
					E('div', { 'class': 'pa200-kpi-sub' }, _('To replace stock PAN-OS or cleanly repartition /dev/sda without opening the chassis, boot pa200-tftp-installer.elf (~16 MB) from U-Boot via TFTP and run:')),
					E('pre', { 'class': 'pa200-pre' },
						'# U-Boot (serial 9600 8-N-1, Ethernet on MGMT):\n' +
						'setenv ipaddr 192.168.1.1; setenv serverip 192.168.1.100\n' +
						'tftpboot 0x20000000 openwrt-octeon-generic-paloalto_pa200-tftp-installer.elf\n' +
						'bootoctlinux 0x20000000 numcores=2 mem=0\n\n' +
						'# Inside live installer shell (with USB prepared by make usb-prep):\n' +
						'pa200-install-from-usb --ram auto --backup-panos')
				]),
				mapEl
			]);

			dom.content(devsBox, buildDeviceCards(initialStatus, runAction));
			return root;
		});
	}
});
