'use strict';
'require view';
'require rpc';
'require ui';
'require dom';

const callProfileStatus = rpc.declare({
	object: 'luci.pa200',
	method: 'getProfileStatus',
	expect: {}
});

const callApplyProfile = rpc.declare({
	object: 'luci.pa200',
	method: 'applyProfile',
	params: ['profile'],
	expect: {}
});

function badge(text, cls) {
	return E('span', { 'class': 'pa200-badge ' + (cls || 'muted') }, text);
}

const PROFILES = [
	{
		id: 'home',
		title: _('Home / Residential'),
		tag: _('Lean & Max Throughput'),
		tagCls: 'ok',
		desc: _('Optimized for home networks: maximum WAN speed, lowest idle RAM/CPU, Adblock + DoH privacy, and per-client bandwidth monitoring. Corporate daemons (FRR, Keepalived, Snort, SNMP, IPsec, CrowdSec, LXC auto) stay stopped.'),
		enables: ['pa200-fancontrol', 'collectd', 'nlbwmon', 'adblock', 'https-dns-proxy'],
		disables: ['frr', 'keepalived', 'snort', 'crowdsec', 'netifyd', 'addrwatch', 'snmpd', 'softflowd', 'rsyslog', 'swanctl', 'openvpn', 'unbound', 'haproxy', 'mwan3', 'pbr', 'banip', 'lxc-auto', 'ttyd']
	},
	{
		id: 'homelab',
		title: _('Homelab / Prosumer'),
		tag: _('Default · Containers & Services'),
		tagCls: 'info',
		desc: _('Balanced preset for homelabs: enables LXC containers, HTTPS Web Terminal (ttyd), HAProxy reverse proxy, banIP, Netifyd L7 DPI, Adblock + DoH, and Policy-Based Routing (pbr). Disables conflicting mwan3 and heavy enterprise daemons.'),
		enables: ['pa200-fancontrol', 'collectd', 'nlbwmon', 'vnstat', 'adblock', 'https-dns-proxy', 'banip', 'netifyd', 'haproxy', 'ttyd', 'lxc-auto', 'pbr'],
		disables: ['frr', 'keepalived', 'snort', 'crowdsec', 'addrwatch', 'snmpd', 'softflowd', 'rsyslog', 'swanctl', 'openvpn', 'unbound', 'mwan3']
	},
	{
		id: 'corp_smb',
		title: _('Corporate SMB / NGFW'),
		tag: _('Security, Multi-WAN & NOC'),
		tagCls: 'warn',
		desc: _('Designed for offices and branch firewalls: enables Multi-WAN (mwan3), banIP, CrowdSec IPS + Bouncer, Netifyd DPI, addrwatch Anti-ARP Spoof, HAProxy, strongSwan IPsec IKEv2, SNMPv3, rsyslog SIEM, and NetFlow/IPFIX. Disables conflicting pbr.'),
		enables: ['pa200-fancontrol', 'collectd', 'nlbwmon', 'vnstat', 'banip', 'crowdsec', 'netifyd', 'addrwatch', 'haproxy', 'mwan3', 'swanctl', 'snmpd', 'rsyslog', 'softflowd', 'ttyd'],
		disables: ['pbr', 'frr', 'keepalived', 'snort', 'openvpn', 'unbound', 'adblock']
	},
	{
		id: 'corp_ha',
		title: _('Corporate Edge / HA'),
		tag: _('Enterprise BGP / OSPF + VRRP'),
		tagCls: 'crit',
		desc: _('Full enterprise edge stack: everything in Corporate SMB plus FRR dynamic routing (BGP/OSPF/Zebra) and Keepalived VRRP High-Availability failover for dual PA-200 clusters. Snort 3 remains opt-in due to CN6320 inline CPU cost.'),
		enables: ['pa200-fancontrol', 'collectd', 'nlbwmon', 'vnstat', 'banip', 'crowdsec', 'netifyd', 'addrwatch', 'haproxy', 'mwan3', 'swanctl', 'snmpd', 'rsyslog', 'softflowd', 'frr', 'keepalived', 'ttyd'],
		disables: ['pbr', 'snort', 'openvpn', 'unbound', 'adblock']
	}
];

return view.extend({
	load: function () {
		return callProfileStatus();
	},

	render: function (initData) {
		const contentBox = E('div', {});

		function renderState(st) {
			st = st || {};
			const active = st.active || 'homelab';
			const conflicts = st.conflicts || [];
			const svcs = st.services || {};

			const conflictNode = conflicts.length
				? E('div', { 'class': 'alert-message warning', 'style': 'margin-bottom:0.8rem;padding:0.75rem;' }, [
					E('strong', {}, _('Active Service Conflicts Detected:')),
					E('ul', { 'style': 'margin:0.4rem 0 0 1.2rem;' }, conflicts.map(function (c) {
						return E('li', {}, c);
					}))
				])
				: E('div', { 'class': 'alert-message info', 'style': 'margin-bottom:0.8rem;padding:0.65rem;' }, [
					E('strong', {}, _('Active Profile: ')),
					badge(active.toUpperCase(), 'ok'),
					st.applied_at ? (' · ' + _('Applied at: ') + st.applied_at) : '',
					' · ',
					_('Zero conflicts detected. Switching profiles never deletes your saved configurations and requires no reboot.')
				]);

			const cards = PROFILES.map(function (p) {
				const isAct = (active === p.id);
				const btn = E('button', {
					'class': 'btn cbi-button ' + (isAct ? 'cbi-button-action' : 'cbi-button-apply'),
					'click': function () {
						ui.showModal(_('Applying Profile: ') + p.title, [
							E('p', { 'class': 'spinning' }, _('Enabling and stopping modules safely (no reboot required)...'))
						]);
						return callApplyProfile(p.id).then(function (res) {
							if (!res || !res.ok) {
								ui.hideModal();
								ui.addNotification(null, E('p', (res && res.error) || _('Failed to apply profile')), 'error');
								return;
							}
							var tries = 0;
							function waitDone() {
								tries++;
								return callProfileStatus().then(function (st) {
									if (st && st.applying && tries < 40) {
										setTimeout(waitDone, 1500);
										return;
									}
									ui.hideModal();
									ui.addNotification(null, E('p', _('Profile "%s" applied successfully!').format(p.title)), 'info');
									renderState(st);
								});
							}
							setTimeout(waitDone, 1500);
						}).catch(function (e) {
							ui.hideModal();
							ui.addNotification(null, E('p', String(e)), 'error');
						});
					}
				}, isAct ? _('Re-Apply Profile') : _('Apply Profile'));

				return E('div', {
					'class': 'pa200-card',
					'style': 'display:flex;flex-direction:column;justify-content:space-between;' + (isAct ? 'border:1px solid #2ea043;' : '')
				}, [
					E('div', {}, [
						E('div', { 'class': 'pa200-card-title' }, [
							E('span', {}, p.title),
							isAct ? badge(_('ACTIVE'), 'ok') : badge(p.tag, p.tagCls)
						]),
						E('p', { 'class': 'pa200-kpi-sub', 'style': 'line-height:1.45;margin:0.4rem 0 0.65rem;' }, p.desc),
						E('div', { 'style': 'font-size:0.8rem;margin-bottom:0.4rem;' }, [
							E('strong', { 'style': 'color:#3fb950;' }, _('Enables: ')),
							E('code', {}, p.enables.join(', '))
						]),
						E('div', { 'style': 'font-size:0.8rem;margin-bottom:0.75rem;opacity:0.85;' }, [
							E('strong', { 'style': 'color:#f85149;' }, _('Disables: ')),
							E('code', {}, p.disables.join(', '))
						])
					]),
					E('div', { 'class': 'pa200-actions-bar' }, [btn])
				]);
			});

			const svcBadges = Object.keys(svcs).sort().map(function (k) {
				return E('span', { 'style': 'margin:2px;display:inline-block;' },
					badge(k + ': ' + (svcs[k] ? 'ON' : 'OFF'), svcs[k] ? 'ok' : 'muted'));
			});

			dom.content(contentBox, E('div', {}, [
				conflictNode,
				E('div', { 'class': 'pa200-grid-2' }, cards),
				E('div', { 'class': 'pa200-card', 'style': 'margin-top:0.85rem;' }, [
					E('div', { 'class': 'pa200-card-title' }, [
						E('span', {}, _('Current Module Boot States (Individual Override Always Allowed)')),
						E('a', { 'class': 'btn cbi-button', 'href': L.url('admin/pa200/overview') }, _('Customize Individually in Dashboard'))
					]),
					E('div', { 'style': 'line-height:2;' }, svcBadges)
				])
			]));
		}

		renderState(initData);

		return E('div', { 'class': 'pa200-wrap' }, [
			E('link', { 'rel': 'stylesheet', 'href': L.resource('pa200/pa200.css') }),
			E('h2', {}, _('Operation Profiles (Presets)')),
			E('p', { 'class': 'cbi-map-descr' },
				_('Select a preset matching your deployment scenario. All packages remain installed on disk; profiles simply enable the right set of modules and stop conflicting or unused daemons. You can still toggle any individual service afterward.')),
			contentBox
		]);
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
