'use strict';
'require view';
'require rpc';
'require poll';
'require ui';
'require dom';

const callLxcApps = rpc.declare({
	object: 'luci.pa200',
	method: 'getLxcApps',
	expect: {}
});

const callSyncLxcApps = rpc.declare({
	object: 'luci.pa200',
	method: 'syncLxcApps',
	expect: {}
});

const callDeployLxcApp = rpc.declare({
	object: 'luci.pa200',
	method: 'deployLxcApp',
	params: ['app_id', 'name', 'bridge', 'ip', 'gw', 'dns', 'ram', 'cpus', 'autostart', 'data_dir'],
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

function fmtGb(mb) {
	mb = Number(mb || 0);
	if (mb >= 1024) return (mb / 1024).toFixed(2) + ' GiB';
	return mb + ' MiB';
}

return view.extend({
	load: function () {
		return Promise.all([
			callLxcApps(),
			callLxcProvisionStatus()
		]);
	},

	render: function (data) {
		let catalogData = data[0] || {};
		const initProv = data[1] || {};
		let activeCategory = 'All';
		let searchTerm = '';

		const logStatusBadge = E('span', {});
		const logPre = E('pre', { 'class': 'pa200-pre', 'style': 'min-height:150px;max-height:320px;overflow:auto;' },
			_('Select an application above and click Deploy to see live installation output.'));
		const logCard = E('div', { 'class': 'pa200-card' }, [
			E('div', { 'class': 'pa200-card-title' }, [
				E('span', {}, _('Live Deployment Output (/tmp/pa200-lxc-provision.log)')),
				logStatusBadge
			]),
			logPre
		]);

		const sourceBadge = E('span', {});
		const filterBar = E('div', { 'class': 'pa200-actions-bar', 'style': 'flex-wrap:wrap;gap:0.4rem;' });
		const gridBox = E('div', { 'class': 'pa200-grid' });

		function updateProvStatus(st) {
			st = st || {};
			const cls = st.active ? 'warn' : (String(st.state || '').indexOf('done:') === 0 ? 'ok' : (String(st.state || '').indexOf('error:') === 0 ? 'crit' : 'muted'));
			dom.content(logStatusBadge, badge(st.active ? _('DEPLOYING') : (st.state || 'idle'), cls));
			if (st.log) {
				logPre.textContent = st.log;
				logPre.scrollTop = logPre.scrollHeight;
			}
		}

		function pollLog() {
			return callLxcProvisionStatus().then(updateProvStatus);
		}

		function openDeployModal(app) {
			const bridges = (catalogData.bridges && catalogData.bridges.length) ? catalogData.bridges : ['br-lan'];
			const nameIn = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'value': app.default_name || app.id });
			const bridgeSel = E('select', { 'class': 'cbi-input-select' }, bridges.map(function (b) {
				return E('option', { 'value': b }, b);
			}));
			const ipIn = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'value': 'dhcp', 'placeholder': 'dhcp or 192.168.1.210/24' });
			const gwIn = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'value': '192.168.1.1' });
			const dnsIn = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'value': '1.1.1.1', 'placeholder': '1.1.1.1, 8.8.8.8' });
			const ramSel = E('select', { 'class': 'cbi-input-select' }, [
				E('option', { 'value': '256M' }, '256 MB'),
				E('option', { 'value': '512M' }, '512 MB'),
				E('option', { 'value': '1024M' }, '1 GB (1024M)'),
				E('option', { 'value': '2048M' }, '2 GB (2048M)'),
				E('option', { 'value': '4096M' }, '4 GB (4096M)')
			]);
			ramSel.value = app.default_ram || '512M';

			const cpuSel = E('select', { 'class': 'cbi-input-select' }, [
				E('option', { 'value': '0-1' }, _('Both Cores (0-1)')),
				E('option', { 'value': '0' }, _('Core 0 Only')),
				E('option', { 'value': '1' }, _('Core 1 Only'))
			]);
			cpuSel.value = app.default_cpus || '0-1';

			const autoChk = E('input', { 'type': 'checkbox', 'checked': 'checked' });
			const dataDirIn = E('input', {
				'type': 'text',
				'class': 'cbi-input-text',
				'style': 'width:100%;',
				'placeholder': '/srv/lxc-data/' + (app.default_name || app.id) + ' (' + _('optional') + ')'
			});

			function mrow(lbl, ctrl, hint) {
				return E('tr', { 'class': 'tr' }, [
					E('td', { 'class': 'td', 'style': 'width:34%;font-weight:600;' }, lbl),
					E('td', { 'class': 'td' }, [
						ctrl,
						hint ? E('div', { 'class': 'pa200-kpi-sub', 'style': 'margin-top:0.15rem;' }, hint) : E('span', {})
					])
				]);
			}

			ui.showModal(_('Deploy Community App: ') + app.name, [
				E('p', {}, app.description || ''),
				E('div', { 'class': 'pa200-actions-bar', 'style': 'margin-bottom:0.5rem;' }, [
					badge(app.category || 'App', 'info'),
					badge((app.distro || 'openwrt') + ' · ' + (app.arch || 'mips64'), 'ok'),
					(app.ports && app.ports.length) ? badge(_('Ports: ') + app.ports.join(', '), 'muted') : E('span', {})
				]),
				E('table', { 'class': 'table' }, [
					mrow(_('Container Name'), nameIn, _('Stored in /srv/lxc/<name>')),
					mrow(_('Host Bridge'), bridgeSel),
					mrow(_('IPv4 Address'), ipIn, _('Use "dhcp" or static CIDR (e.g. 192.168.1.53/24)')),
					mrow(_('Default Gateway'), gwIn),
					mrow(_('DNS Server(s)'), dnsIn, _('Separate from Gateway (comma or space separated)')),
					mrow(_('Memory Limit'), ramSel, _('Recommended: ') + (app.default_ram || '512M')),
					mrow(_('CPU Affinity'), cpuSel),
					mrow(_('Disk Storage'), E('span', { 'class': 'pa200-kpi-sub' }, _('Shared /srv/lxc SSD space (no fixed per-container disk quota; uses available free disk).'))),
					mrow(_('Persistent Data Dir (Host → /data)'), dataDirIn, _('Optional host path under /srv/... or /mnt/... mounted at /data. Persists even if container is destroyed/reprovisioned.')),
					mrow(_('Autostart'), E('label', {}, [autoChk, ' ', _('Start automatically when PA-200 boots')]))
				]),
				E('div', { 'class': 'right', 'style': 'margin-top:0.85rem;' }, [
					E('button', { 'class': 'btn', 'click': ui.hideModal }, _('Cancel')),
					' ',
					E('button', {
						'class': 'btn cbi-button-apply',
						'click': function () {
							const ctName = nameIn.value.trim() || app.default_name || app.id;
							callDeployLxcApp(
								app.id,
								ctName,
								bridgeSel.value,
								ipIn.value.trim() || 'dhcp',
								gwIn.value.trim() || '192.168.1.1',
								dnsIn.value.trim(),
								ramSel.value,
								cpuSel.value,
								autoChk.checked ? 1 : 0,
								dataDirIn.value.trim()
							).then(function (res) {
								ui.hideModal();
								if (res && res.ok) {
									ui.addNotification(null, E('p', {}, _('Deploying ') + app.name + _(' into container ') + res.name + '...'), 'info');
									pollLog();
									logCard.scrollIntoView({ behavior: 'smooth', block: 'nearest' });
								} else {
									ui.addNotification(null, E('p', {}, (res && res.error) || _('Failed to start deployment')), 'error');
								}
							});
						}
					}, _('Deploy Container'))
				])
			]);
		}

		function renderCatalog() {
			const apps = catalogData.apps || [];
			const catSet = ['All'];
			apps.forEach(function (a) {
				if (a.category && catSet.indexOf(a.category) < 0)
					catSet.push(a.category);
			});

			dom.content(sourceBadge, badge(
				catalogData.source === 'github'
					? (_('GitHub Synced') + (catalogData.synced_at ? ' · ' + catalogData.synced_at : ''))
					: (_('Built-in Catalog v') + (catalogData.catalog_version || '5.1.1')),
				catalogData.source === 'github' ? 'ok' : 'info'
			));

			dom.content(filterBar, catSet.map(function (cat) {
				const active = (cat === activeCategory);
				return E('button', {
					'type': 'button',
					'class': 'btn cbi-button' + (active ? ' cbi-button-apply' : ''),
					'click': function () {
						activeCategory = cat;
						renderCatalog();
					}
				}, cat);
			}));

			const q = searchTerm.toLowerCase();
			const filtered = apps.filter(function (a) {
				if (activeCategory !== 'All' && a.category !== activeCategory)
					return false;
				if (!q) return true;
				const hay = ((a.name || '') + ' ' + (a.id || '') + ' ' + (a.category || '') + ' ' + (a.description || '')).toLowerCase();
				return hay.indexOf(q) >= 0;
			});

			if (!filtered.length) {
				dom.content(gridBox, E('div', { 'class': 'pa200-card' },
					E('div', { 'class': 'pa200-kpi-sub' }, _('No community scripts match your filter.'))));
				return;
			}

			dom.content(gridBox, filtered.map(function (app) {
				const portTxt = (app.ports && app.ports.length) ? app.ports.join(', ') : _('outbound only');
				return E('div', { 'class': 'pa200-card', 'style': 'display:flex;flex-direction:column;justify-content:space-between;' }, [
					E('div', {}, [
						E('div', { 'class': 'pa200-card-title' }, [
							E('span', {}, app.name),
							badge(app.category || 'App', 'info')
						]),
						E('div', { 'class': 'pa200-actions-bar', 'style': 'margin-bottom:0.4rem;' }, [
							badge((app.distro || 'openwrt') + ' ' + (app.arch || 'mips64'), 'ok'),
							badge('RAM ' + (app.default_ram || '512M'), 'muted'),
							app.web_port ? badge('Web :' + app.web_port, 'warn') : E('span', {})
						]),
						E('div', { 'class': 'pa200-kpi-sub', 'style': 'margin-bottom:0.5rem;line-height:1.4;' }, app.description || ''),
						E('div', { 'class': 'pa200-kpi-sub', 'style': 'opacity:0.85;' }, _('Ports: ') + portTxt)
					]),
					E('div', { 'class': 'pa200-actions-bar', 'style': 'margin-top:0.65rem;justify-content:space-between;' }, [
						E('code', { 'style': 'font-size:0.75rem;' }, app.id),
						E('button', {
							'type': 'button',
							'class': 'btn cbi-button cbi-button-apply',
							'click': function () { openDeployModal(app); }
						}, _('Deploy'))
					])
				]);
			}));
		}

		const searchIn = E('input', {
			'type': 'text',
			'class': 'cbi-input-text',
			'placeholder': _('Search services (e.g. adguard, mqtt, postgres, syncthing, tailscale)...'),
			'style': 'width:100%;max-width:420px;'
		});
		searchIn.addEventListener('input', function () {
			searchTerm = searchIn.value.trim();
			renderCatalog();
		});

		const syncBtn = E('button', {
			'type': 'button',
			'class': 'btn cbi-button cbi-button-action',
			'click': function () {
				syncBtn.disabled = true;
				syncBtn.textContent = _('Syncing...');
				callSyncLxcApps().then(function (res) {
					syncBtn.disabled = false;
					syncBtn.textContent = _('Sync Catalog (GitHub)');
					if (res && res.ok) {
						ui.addNotification(null, E('p', {}, res.message || _('Catalog synced from GitHub!')), 'info');
						return callLxcApps().then(function (fresh) {
							catalogData = fresh || catalogData;
							renderCatalog();
						});
					} else {
						ui.addNotification(null, E('p', {}, (res && res.error) || _('Catalog sync failed')), 'error');
					}
				}).catch(function (err) {
					syncBtn.disabled = false;
					syncBtn.textContent = _('Sync Catalog (GitHub)');
					ui.addNotification(null, E('p', {}, String(err)), 'error');
				});
			}
		}, _('Sync Catalog (GitHub)'));

		const internetNotice = E('div', { 'class': 'pa200-card', 'style': 'border-left:4px solid #0ea5e9;padding:0.75rem 1rem;' }, [
			E('div', { 'style': 'display:flex;justify-content:space-between;align-items:center;flex-wrap:wrap;gap:0.5rem;' }, [
				E('div', {}, [
					E('strong', {}, _('Internet Connection Required · On-Demand Scripts')),
					E('div', { 'class': 'pa200-subtitle', 'style': 'margin-top:0.2rem;' }, [
						_('Catalog metadata is synced from '),
						E('a', { 'href': 'https://github.com/ph7ti/octeon-openwrt-scripts', 'target': '_blank', 'rel': 'noopener' }, 'ph7ti/octeon-openwrt-scripts'),
						_(' and individual app recipes are downloaded on demand when you click Deploy.')
					])
				]),
				E('div', { 'style': 'display:flex;gap:0.4rem;flex-wrap:wrap;' }, [
					badge(catalogData.online ? _('Internet: Online') : _('Internet: Offline'), catalogData.online ? 'ok' : 'warn'),
					badge(
						catalogData.rootfs_cached
							? _('OpenWrt Lite Base: Cached')
							: (catalogData.rootfs_prefetching ? _('OpenWrt Lite Base: Preparing...') : _('OpenWrt Lite Base: Pending')),
						catalogData.rootfs_cached ? 'ok' : (catalogData.rootfs_prefetching ? 'warn' : 'muted')
					)
				])
			])
		]);

		const root = E('div', { 'class': 'pa200-wrap' }, [
			E('link', { 'rel': 'stylesheet', 'href': L.resource('pa200/pa200.css') }),
			E('div', { 'class': 'pa200-header-bar' }, [
				E('div', { 'class': 'pa200-title-block' }, [
					E('h2', {}, _('Octeon OpenWrt Lite / LXC App Store')),
					E('div', { 'class': 'pa200-subtitle' }, [
						_('1-click self-hosted services for MIPS64 OcteonPlus · Free SSD: '),
						fmtGb(catalogData.storage_avail_mb)
					])
				]),
				E('div', { 'class': 'pa200-actions-bar' }, [
					sourceBadge,
					syncBtn,
					E('a', { 'class': 'btn cbi-button', 'href': L.url('admin/containers/list') }, _('Containers'))
				])
			]),
			internetNotice,
			E('div', { 'class': 'pa200-card' }, [
				E('div', { 'class': 'pa200-actions-bar', 'style': 'justify-content:space-between;flex-wrap:wrap;gap:0.6rem;' }, [
					filterBar,
					searchIn
				])
			]),
			gridBox,
			logCard
		]);

		renderCatalog();
		updateProvStatus(initProv);
		poll.add(pollLog, 2);

		return root;
	},

	handleSave: null,
	handleSaveApply: null,
	handleReset: null
});
