'use strict';
'require view';
'require rpc';
'require poll';
'require ui';
'require dom';

const callTsStatus = rpc.declare({
	object: 'luci.pa200',
	method: 'getTailscaleStatus',
	expect: {}
});

const callTsAction = rpc.declare({
	object: 'luci.pa200',
	method: 'tailscaleAction',
	params: ['action', 'authkey'],
	expect: {}
});

const callTsSaveConfig = rpc.declare({
	object: 'luci.pa200',
	method: 'saveTailscaleConfig',
	params: ['hostname', 'accept_routes', 'accept_dns', 'advertise_exit_node', 'exit_node', 'advertise_routes', 'ssh'],
	expect: {}
});

function badge(text, cls) {
	return E('span', { 'class': 'pa200-badge ' + (cls || 'muted') }, text);
}

function fmtBytes(b) {
	b = Number(b || 0);
	if (b >= 1073741824) return (b / 1073741824).toFixed(2) + ' GB';
	if (b >= 1048576) return (b / 1048576).toFixed(1) + ' MB';
	if (b >= 1024) return (b / 1024).toFixed(0) + ' KB';
	return b + ' B';
}

return view.extend({
	load: function () {
		return callTsStatus();
	},

	render: function (initData) {
		const statusBox = E('div', {});
		const authUrlBox = E('div', {});
		const peersBox = E('div', {});
		const logPre = E('pre', { 'class': 'pa200-pre', 'style': 'max-height:180px;overflow:auto;' }, '');

		const cfg = (initData && initData.config) || {};
		const authKeyInp = E('input', {
			'type': 'password',
			'class': 'cbi-input-text',
			'placeholder': 'tskey-auth-... (' + _('optional — leave blank for interactive Login URL') + ')',
			'style': 'width:100%;max-width:420px;'
		});
		const hostInp = E('input', {
			'type': 'text', 'class': 'cbi-input-text',
			'value': cfg.hostname || '',
			'placeholder': 'pa200-router',
			'style': 'width:100%;max-width:260px;'
		});
		const routesInp = E('input', {
			'type': 'text', 'class': 'cbi-input-text',
			'value': cfg.advertise_routes || '',
			'placeholder': '192.168.1.0/24,10.0.0.0/24',
			'style': 'width:100%;max-width:340px;'
		});
		const exitNodeInp = E('input', {
			'type': 'text', 'class': 'cbi-input-text',
			'value': cfg.exit_node || '',
			'placeholder': _('Optional exit node IP (e.g. 100.x.y.z)'),
			'style': 'width:100%;max-width:260px;'
		});
		const acceptRoutesChk = E('input', { 'type': 'checkbox', 'checked': cfg.accept_routes ? 'checked' : null });
		const acceptDnsChk = E('input', { 'type': 'checkbox', 'checked': (cfg.accept_dns == null || cfg.accept_dns) ? 'checked' : null });
		const advExitChk = E('input', { 'type': 'checkbox', 'checked': cfg.advertise_exit_node ? 'checked' : null });
		const sshChk = E('input', { 'type': 'checkbox', 'checked': cfg.ssh ? 'checked' : null });

		function renderLive(st) {
			st = st || {};
			const state = st.backend_state || 'Stopped';
			const stateCls = state === 'Running' ? 'ok' : (state === 'NeedsLogin' ? 'warn' : 'muted');
			const selfNode = st.self || {};
			const ips = (selfNode.ips && selfNode.ips.length) ? selfNode.ips.join(', ') : '-';

			dom.content(statusBox, E('div', { 'class': 'pa200-grid' }, [
				E('div', { 'class': 'pa200-card' }, [
					E('div', { 'class': 'pa200-card-title' }, [
						E('span', {}, _('Tailscale Daemon')),
						badge(st.running ? _('RUNNING') : _('STOPPED'), st.running ? 'ok' : 'crit')
					]),
					E('div', { 'class': 'pa200-kpi-val' }, state),
					E('div', { 'class': 'pa200-kpi-sub' },
						(st.installed ? (_('Version: ') + (st.version || 'installed')) : _('Package tailscale not installed')) +
						' · ' + (st.enabled ? _('Boot: Enabled') : _('Boot: Disabled'))
					)
				]),
				E('div', { 'class': 'pa200-card' }, [
					E('div', { 'class': 'pa200-card-title' }, [
						E('span', {}, _('Node Identity & IPs')),
						badge(selfNode.online ? _('ONLINE') : _('OFFLINE'), stateCls)
					]),
					E('div', { 'class': 'pa200-kpi-val', 'style': 'font-size:1.15rem;' }, ips),
					E('div', { 'class': 'pa200-kpi-sub' },
						_('Hostname: ') + (selfNode.hostname || '-') +
						(st.magic_dns_suffix ? (' · MagicDNS: ' + st.magic_dns_suffix) : '')
					)
				]),
				E('div', { 'class': 'pa200-card' }, [
					E('div', { 'class': 'pa200-card-title' }, [
						E('span', {}, _('Tailnet Peers')),
						badge(String((st.peers || []).length), 'info')
					]),
					E('div', { 'class': 'pa200-kpi-val' },
						String((st.peers || []).filter(function (p) { return p.online; }).length) + ' ' + _('online')
					),
					E('div', { 'class': 'pa200-kpi-sub' }, _('Total peers visible in your Tailnet'))
				])
			]));

			if (st.auth_url) {
				dom.content(authUrlBox, E('div', {
					'class': 'alert-message warning',
					'style': 'margin:0.75rem 0;padding:0.8rem;'
				}, [
					E('strong', {}, _('Authentication Required: ')),
					E('span', {}, _('Open the Tailscale login link below to authorize this PA-200 node: ')),
					E('a', { 'href': st.auth_url, 'target': '_blank', 'rel': 'noopener', 'style': 'font-weight:700;text-decoration:underline;' }, st.auth_url)
				]));
			} else {
				dom.content(authUrlBox, '');
			}

			const peers = st.peers || [];
			const peerRows = peers.map(function (p) {
				return E('tr', { 'class': 'tr' }, [
					E('td', { 'class': 'td' }, E('strong', {}, p.hostname || '-')),
					E('td', { 'class': 'td' }, E('code', {}, (p.ips || []).join(', ') || '-')),
					E('td', { 'class': 'td' }, p.os || '-'),
					E('td', { 'class': 'td' }, badge(p.online ? _('Online') : _('Offline'), p.online ? 'ok' : 'muted')),
					E('td', { 'class': 'td' }, p.cur_addr ? ('Direct (' + p.cur_addr + ')') : (p.relay ? ('DERP (' + p.relay + ')') : '-')),
					E('td', { 'class': 'td' }, fmtBytes(p.rx_bytes) + ' / ' + fmtBytes(p.tx_bytes))
				]);
			});

			dom.content(peersBox, E('div', { 'class': 'pa200-card', 'style': 'margin-top:0.8rem;' }, [
				E('div', { 'class': 'pa200-card-title' }, E('span', {}, _('Tailnet Peers'))),
				peers.length ? E('table', { 'class': 'table' }, [
					E('tr', { 'class': 'tr table-titles' }, [
						E('th', { 'class': 'th' }, _('Hostname')),
						E('th', { 'class': 'th' }, _('Tailscale IP')),
						E('th', { 'class': 'th' }, _('OS')),
						E('th', { 'class': 'th' }, _('Status')),
						E('th', { 'class': 'th' }, _('Path')),
						E('th', { 'class': 'th' }, _('RX / TX'))
					])
				].concat(peerRows)) : E('p', { 'style': 'opacity:0.75;' }, _('No peers connected yet.'))
			]));

			logPre.textContent = st.up_log || _('No recent Tailscale CLI output.');
		}

		function doAction(act) {
			return callTsAction(act, act === 'up' ? (authKeyInp.value || '') : '').then(function (res) {
				if (res && res.ok) {
					ui.addNotification(null, E('p', _('Tailscale action "%s" executed.').format(act)), 'info');
					if (act === 'up') authKeyInp.value = '';
				} else {
					ui.addNotification(null, E('p', (res && res.error) || _('Tailscale action failed')), 'error');
				}
				return callTsStatus().then(renderLive);
			});
		}

		function saveAndApply(alsoUp) {
			return callTsSaveConfig(
				hostInp.value.trim(),
				acceptRoutesChk.checked ? 1 : 0,
				acceptDnsChk.checked ? 1 : 0,
				advExitChk.checked ? 1 : 0,
				exitNodeInp.value.trim(),
				routesInp.value.trim(),
				sshChk.checked ? 1 : 0
			).then(function (res) {
				if (!res || !res.ok) {
					ui.addNotification(null, E('p', (res && res.error) || _('Failed to save Tailscale settings')), 'error');
					return;
				}
				ui.addNotification(null, E('p', _('Tailscale configuration saved.')), 'info');
				if (alsoUp) return doAction('up');
			});
		}

		renderLive(initData);

		poll.add(function () {
			return callTsStatus().then(renderLive);
		}, 6);

		return E('div', { 'class': 'pa200-wrap' }, [
			E('h2', {}, _('Tailscale Mesh VPN')),
			E('p', { 'class': 'cbi-map-descr' }, _('Visual management for Tailscale on the PA-200 host: authenticate via browser Login URL or Auth Key, advertise LAN subnets, configure Exit Nodes, and monitor Tailnet peers.')),
			statusBox,
			authUrlBox,

			E('div', { 'class': 'pa200-card', 'style': 'margin-top:0.8rem;' }, [
				E('div', { 'class': 'pa200-card-title' }, E('span', {}, _('Connection & Authentication'))),
				E('div', { 'style': 'display:flex;flex-wrap:wrap;gap:0.5rem;align-items:center;margin-bottom:0.75rem;' }, [
					E('strong', {}, _('Auth Key:')),
					authKeyInp
				]),
				E('div', { 'style': 'display:flex;flex-wrap:wrap;gap:0.45rem;' }, [
					E('button', { 'class': 'btn cbi-button cbi-button-apply', 'click': function () { return saveAndApply(true); } }, _('Connect / Apply (tailscale up)')),
					E('button', { 'class': 'btn cbi-button cbi-button-action', 'click': function () { return doAction('down'); } }, _('Disconnect (down)')),
					E('button', { 'class': 'btn cbi-button', 'click': function () { return doAction('restart'); } }, _('Restart Daemon')),
					E('button', { 'class': 'btn cbi-button', 'click': function () { return doAction('enable'); } }, _('Enable at Boot')),
					E('button', { 'class': 'btn cbi-button cbi-button-negative', 'click': function () { return doAction('logout'); } }, _('Logout'))
				])
			]),

			E('div', { 'class': 'pa200-card', 'style': 'margin-top:0.8rem;' }, [
				E('div', { 'class': 'pa200-card-title' }, E('span', {}, _('Routing & Node Options'))),
				E('div', { 'style': 'display:grid;grid-template-columns:repeat(auto-fit,minmax(260px,1fr));gap:0.75rem;' }, [
					E('div', {}, [E('label', { 'style': 'display:block;font-weight:600;margin-bottom:3px;' }, _('Node Hostname')), hostInp]),
					E('div', {}, [E('label', { 'style': 'display:block;font-weight:600;margin-bottom:3px;' }, _('Advertise Subnets (CIDRs)')), routesInp]),
					E('div', {}, [E('label', { 'style': 'display:block;font-weight:600;margin-bottom:3px;' }, _('Use Exit Node')), exitNodeInp])
				]),
				E('div', { 'style': 'display:flex;flex-wrap:wrap;gap:1.2rem;margin:0.8rem 0;' }, [
					E('label', {}, [acceptRoutesChk, ' ', _('Accept Subnet Routes')]),
					E('label', {}, [acceptDnsChk, ' ', _('Accept MagicDNS')]),
					E('label', {}, [advExitChk, ' ', _('Advertise as Exit Node')]),
					E('label', {}, [sshChk, ' ', _('Enable Tailscale SSH')])
				]),
				E('button', { 'class': 'btn cbi-button cbi-button-apply', 'click': function () { return saveAndApply(false); } }, _('Save Settings'))
			]),

			peersBox,

			E('div', { 'class': 'pa200-card', 'style': 'margin-top:0.8rem;' }, [
				E('div', { 'class': 'pa200-card-title' }, E('span', {}, _('Recent CLI Output'))),
				logPre
			])
		]);
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
