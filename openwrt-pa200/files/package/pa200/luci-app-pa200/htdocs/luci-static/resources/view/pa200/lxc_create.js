'use strict';
'require view';
'require rpc';
'require poll';
'require ui';
'require dom';

const callLxcOverview = rpc.declare({
	object: 'luci.pa200',
	method: 'getLxcOverview',
	expect: {}
});

const callLxcProvision = rpc.declare({
	object: 'luci.pa200',
	method: 'lxcProvision',
	params: ['name', 'distro', 'url', 'arch', 'bridge', 'ip', 'gw', 'dns', 'ram', 'cpus', 'autostart', 'start_now', 'data_dir'],
	expect: {}
});

const callLxcProvisionStatus = rpc.declare({
	object: 'luci.pa200',
	method: 'getLxcProvisionStatus',
	expect: {}
});

function badge(text, cls) {
	return E('span', { 'class': 'pa200-badge ' + (cls || 'muted') }, text);
}

return view.extend({
	load: function () {
		return Promise.all([
			callLxcOverview(),
			callLxcProvisionStatus()
		]);
	},

	render: function (data) {
		const ov = data[0] || {};
		const initProv = data[1] || {};
		const bridges = (ov.bridges && ov.bridges.length) ? ov.bridges : ['br-lan'];

		const nameIn = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'placeholder': 'openwrt1', 'value': 'ct1' });
		const distroSel = E('select', { 'class': 'cbi-input-select' }, [
			E('option', { 'value': 'openwrt' }, _('OpenWrt 24.10 (mips64 musl — Recommended, ~4 MB, Maintained)')),
			E('option', { 'value': 'gentoo' }, _('Gentoo Linux (mips3_n64-openrc — Full 64-bit Linux, Maintained)')),
			E('option', { 'value': 'alpine' }, _('Alpine Linux 3.14 (mips64 musl — ~3 MB, EOL Lab/LAN Only)')),
			E('option', { 'value': 'custom' }, _('Custom Rootfs URL / Local / USB Tarball (e.g. Debian 10 mips O32)'))
		]);
		const archSel = E('select', { 'class': 'cbi-input-select' }, [
			E('option', { 'value': 'mips64' }, _('mips64 (64-bit Big-Endian — OpenWrt / Gentoo / Alpine)')),
			E('option', { 'value': 'mips' }, _('mips (32-bit Big-Endian O32 — Debian 10 Buster)'))
		]);
		const urlIn = E('input', {
			'type': 'text',
			'class': 'cbi-input-text',
			'style': 'width:100%;',
			'placeholder': _('Optional for built-in distros; required for Custom (https://... or /mnt/usb/debian.tar.gz)')
		});
		const bridgeSel = E('select', { 'class': 'cbi-input-select' }, bridges.map(function (b) {
			return E('option', { 'value': b }, b);
		}));
		const ipIn = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'value': 'dhcp', 'placeholder': 'dhcp or 192.168.1.210/24' });
		const gwIn = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'value': '192.168.1.1', 'placeholder': '192.168.1.1' });
		const dnsIn = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'value': '1.1.1.1', 'placeholder': '1.1.1.1, 8.8.8.8 (empty = DHCP)' });
		const ramSel = E('select', { 'class': 'cbi-input-select' }, [
			E('option', { 'value': '256M' }, '256 MB'),
			E('option', { 'value': '512M', 'selected': 'selected' }, '512 MB'),
			E('option', { 'value': '1024M' }, '1 GB (1024M)'),
			E('option', { 'value': '2048M' }, '2 GB (2048M)'),
			E('option', { 'value': '4096M' }, '4 GB (4096M)')
		]);
		const cpuSel = E('select', { 'class': 'cbi-input-select' }, [
			E('option', { 'value': '0-1', 'selected': 'selected' }, _('Both Cores (0-1)')),
			E('option', { 'value': '0' }, _('Core 0 Only')),
			E('option', { 'value': '1' }, _('Core 1 Only'))
		]);
		const autoChk = E('input', { 'type': 'checkbox' });
		const startChk = E('input', { 'type': 'checkbox', 'checked': 'checked' });
		const dataDirIn = E('input', {
			'type': 'text',
			'class': 'cbi-input-text',
			'style': 'width:100%;',
			'placeholder': '/srv/lxc-data/ct1 (' + _('optional — mounted at /data inside container, survives deletion') + ')'
		});
		const diskAvailMb = Number((ov.storage && ov.storage.avail_mb) || 0);
		const diskTotalMb = Number((ov.storage && ov.storage.total_mb) || 0);
		const diskInfoText = diskTotalMb > 0
			? (_('Shared ext4 storage on /srv/lxc: ') + (diskAvailMb / 1024).toFixed(2) + ' GiB ' + _('free of') + ' ' + (diskTotalMb / 1024).toFixed(2) + ' GiB (' + _('no fixed per-container quota yet — shares available SSD space; per-container quota planned for a future release') + ').')
			: _('Shared ext4 storage on /srv/lxc (no fixed per-container disk quota; shares available SSD space).');

		distroSel.addEventListener('change', function () {
			if (distroSel.value === 'gentoo') {
				ramSel.value = '2048M';
				archSel.value = 'mips64';
			} else if (distroSel.value === 'openwrt' || distroSel.value === 'alpine') {
				ramSel.value = '512M';
				archSel.value = 'mips64';
			}
		});

		const logStatusBadge = E('span', {});
		const logPre = E('pre', { 'class': 'pa200-pre', 'style': 'min-height:180px;' }, _('No provisioning log yet.'));

		function updateProvStatus(st) {
			st = st || {};
			const cls = st.active ? 'warn' : (String(st.state || '').indexOf('done:') === 0 ? 'ok' : (String(st.state || '').indexOf('error:') === 0 ? 'crit' : 'muted'));
			dom.content(logStatusBadge, badge(st.active ? _('RUNNING') : (st.state || 'idle'), cls));
			if (st.log) {
				logPre.textContent = st.log;
				logPre.scrollTop = logPre.scrollHeight;
			}
		}

		function pollLog() {
			return callLxcProvisionStatus().then(updateProvStatus);
		}

		const submitBtn = E('button', {
			'class': 'btn cbi-button cbi-button-apply',
			'click': function () {
				callLxcProvision(
					nameIn.value.trim(),
					distroSel.value,
					urlIn.value.trim(),
					archSel.value,
					bridgeSel.value,
					ipIn.value.trim() || 'dhcp',
					gwIn.value.trim() || '192.168.1.1',
					dnsIn.value.trim(),
					ramSel.value,
					cpuSel.value,
					autoChk.checked ? 1 : 0,
					startChk.checked ? 1 : 0,
					dataDirIn.value.trim()
				).then(function (res) {
					if (res && res.ok) {
						ui.addNotification(null, E('p', {}, _('Provisioning started for container ') + res.name + '.'), 'info');
						pollLog();
					} else {
						ui.addNotification(null, E('p', {}, (res && res.error) || _('Failed to start provisioning')), 'error');
					}
				});
			}
		}, _('Create & Provision Container'));

		function row(label, ctrl, hint) {
			return E('tr', { 'class': 'tr' }, [
				E('td', { 'class': 'td', 'style': 'width:32%;font-weight:600;' }, label),
				E('td', { 'class': 'td' }, [
					ctrl,
					hint ? E('div', { 'class': 'pa200-kpi-sub', 'style': 'margin-top:0.2rem;' }, hint) : E('span', {})
				])
			]);
		}

		const localArchives = ov.local_archives || [];
		const quickPicks = localArchives.length
			? E('div', { 'class': 'pa200-actions-bar', 'style': 'margin-top:0.3rem;' }, localArchives.map(function (p) {
				return E('button', {
					'class': 'btn cbi-button',
					'click': function () {
						distroSel.value = 'custom';
						urlIn.value = p;
					}
				}, p);
			}))
			: E('span', {});

		const root = E('div', { 'class': 'pa200-wrap' }, [
			E('link', { 'rel': 'stylesheet', 'href': L.resource('pa200/pa200.css') }),
			E('div', { 'class': 'pa200-header-bar' }, [
				E('div', { 'class': 'pa200-title-block' }, [
					E('h2', {}, _('Provision Native MIPS64 / MIPS32 LXC Container')),
					E('div', { 'class': 'pa200-subtitle' }, _('1-click deployment for PA-200 Big-Endian hardware — runs asynchronously with live progress log'))
				]),
				E('div', { 'class': 'pa200-actions-bar' }, [
					E('a', { 'class': 'btn cbi-button', 'href': L.url('admin/containers/list') }, _('Back to Containers'))
				])
			]),
			E('div', { 'class': 'pa200-card' }, [
				E('div', { 'class': 'pa200-card-title' }, E('span', {}, _('Container Specification'))),
				E('table', { 'class': 'table' }, [
					row(_('Container Name'), nameIn, _('Alphanumeric, hyphens, underscores (stored in /srv/lxc/<name>).')),
					row(_('Distribution Template'), distroSel, _('Gentoo & OpenWrt 24.10 receive active security updates. Keep EOL Alpine 3.14 / Debian Buster in isolated LANs.')),
					row(_('Architecture / ABI'), archSel, _('v5.0 kernel enables both 64-bit mips64 and 32-bit O32 mips (Debian Buster).')),
					row(_('Custom Tarball URL / Path'), E('div', {}, [urlIn, quickPicks]), _('Leave blank for official OpenWrt/Gentoo/Alpine mirrors, or enter an HTTP(S) URL or local/USB .tar.gz/.tar.xz path.')),
					row(_('Host Bridge'), bridgeSel, _('Virtual Ethernet (veth) eth0 inside the container attaches to this host bridge.')),
					row(_('IPv4 Address'), ipIn, _('Use "dhcp" or static CIDR such as 192.168.1.210/24.')),
					row(_('Default Gateway'), gwIn, _('IPv4 default route gateway when using a static IP address.')),
					row(_('DNS Server(s)'), dnsIn, _('Separate from Gateway. Enter one or more DNS IPs separated by commas or spaces (e.g. 1.1.1.1, 8.8.8.8). Leave blank to use DHCP DNS.')),
					row(_('Memory Limit (cgroup2)'), ramSel, _('Maximum RAM allocated to this container (PA-200 supports 4 GB or 8 GB ECC).')),
					row(_('CPU Affinity'), cpuSel, _('Pin to Core 0, Core 1, or allow both CN6320 cores.')),
					row(_('Disk Allocation'), E('div', { 'class': 'pa200-kpi-sub', 'style': 'font-weight:500;' }, diskInfoText)),
					row(_('Persistent Data Dir (Host → /data)'), dataDirIn, _('Optional host directory under /srv/... or /mnt/... bind-mounted at /data inside the container. Survives container deletion and reprovisioning (ideal for databases and persistent configs).')),
					row(_('Startup Options'), E('div', { 'class': 'pa200-actions-bar' }, [
						E('label', {}, [startChk, ' ', _('Start immediately after creation')]),
						E('label', {}, [autoChk, ' ', _('Autostart on PA-200 boot (lxc-auto)')])
					]))
				]),
				E('div', { 'class': 'pa200-actions-bar', 'style': 'margin-top:0.5rem;' }, [submitBtn])
			]),
			E('div', { 'class': 'pa200-card' }, [
				E('div', { 'class': 'pa200-card-title' }, [
					E('span', {}, _('Live Provisioning Output (/tmp/pa200-lxc-provision.log)')),
					logStatusBadge
				]),
				logPre
			])
		]);

		updateProvStatus(initProv);
		poll.add(pollLog, 2);

		return root;
	},

	handleSave: null,
	handleSaveApply: null,
	handleReset: null
});
