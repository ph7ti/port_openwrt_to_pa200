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

const callLxcAction = rpc.declare({
	object: 'luci.pa200',
	method: 'lxcAction',
	params: ['name', 'action', 'target_name'],
	expect: {}
});

const callLxcGetConfig = rpc.declare({
	object: 'luci.pa200',
	method: 'lxcGetConfig',
	params: ['name'],
	expect: {}
});

const callLxcSaveConfig = rpc.declare({
	object: 'luci.pa200',
	method: 'lxcSaveConfig',
	params: ['name', 'content'],
	expect: {}
});

const callLxcExec = rpc.declare({
	object: 'luci.pa200',
	method: 'lxcExec',
	params: ['name', 'command'],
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

function openConfigModal(name, onSaved) {
	callLxcGetConfig(name).then(function (res) {
		if (!res || res.ok === false) {
			ui.addNotification(null, E('p', {}, (res && res.error) || _('Failed to read config')), 'error');
			return;
		}
		const ta = E('textarea', {
			'class': 'cbi-input-textarea',
			'style': 'width:100%;min-height:300px;font-family:monospace;font-size:0.82rem;'
		}, res.content || '');

		ui.showModal(_('LXC Config: ') + name, [
			E('p', {}, _('Editing ') + '/srv/lxc/' + name + '/config' + _(' (restart container to apply changes).')),
			ta,
			E('div', { 'class': 'right', 'style': 'margin-top:0.75rem;' }, [
				E('button', { 'class': 'btn', 'click': ui.hideModal }, _('Cancel')),
				' ',
				E('button', {
					'class': 'btn cbi-button-apply',
					'click': function () {
						callLxcSaveConfig(name, ta.value).then(function (sres) {
							ui.hideModal();
							if (sres && sres.ok) {
								ui.addNotification(null, E('p', {}, _('Saved config for ') + name), 'info');
								if (onSaved) onSaved();
							} else {
								ui.addNotification(null, E('p', {}, (sres && sres.error) || _('Save failed')), 'error');
							}
						});
					}
				}, _('Save Config'))
			])
		]);
	});
}

function getContainerTtyUrl(name) {
	// ttyd uses TLS (/etc/uhttpd.crt) on port 7681 to prevent Mixed Active Content blocks under HTTPS LuCI
	const proto = 'https:';
	const host = window.location.hostname || '192.168.1.1';
	return proto + '//' + host + ':7681/?arg=' + encodeURIComponent(name);
}

function openConsoleModal(name) {
	const ttyUrl = getContainerTtyUrl(name);
	ui.showModal(_('Interactive Container Console: ') + name, [
		E('div', { 'class': 'pa200-kpi-sub', 'style': 'margin-bottom:0.5rem;' },
			_('Automatically attached via ') + 'lxc-attach -n ' + name + _(' (ttyd LAN-only port 7681).')),
		E('iframe', {
			'src': ttyUrl,
			'style': 'width:100%;height:65vh;min-height:380px;border:1px solid #30363d;border-radius:6px;background:#000;'
		}),
		E('div', { 'class': 'right', 'style': 'margin-top:0.75rem;' }, [
			E('a', { 'class': 'btn cbi-button cbi-button-action', 'href': ttyUrl, 'target': '_blank', 'rel': 'noopener' }, _('Open Fullscreen Tab')),
			' ',
			E('button', { 'class': 'btn', 'click': ui.hideModal }, _('Close'))
		])
	]);
}

function openExecModal(name) {
	const cmdInput = E('input', {
		'type': 'text',
		'class': 'cbi-input-text',
		'style': 'width:100%;',
		'placeholder': 'uname -a; ip -4 addr; free -m',
		'value': 'uname -a && ip -4 -o addr show eth0'
	});
	const outPre = E('pre', { 'class': 'pa200-pre', 'style': 'margin-top:0.6rem;min-height:120px;' }, _('Enter a shell command and click Execute.'));

	function run() {
		outPre.textContent = _('Executing inside ') + name + '...';
		callLxcExec(name, cmdInput.value).then(function (res) {
			if (res && res.ok) {
				outPre.textContent = res.output || _('(no output)');
			} else {
				outPre.textContent = (res && res.error) || _('Execution failed');
			}
		});
	}

	ui.showModal(_('Run Command in Container: ') + name, [
		E('div', { 'class': 'pa200-actions-bar', 'style': 'width:100%;' }, [
			cmdInput,
			E('button', { 'class': 'btn cbi-button-apply', 'click': run }, _('Execute'))
		]),
		outPre,
		E('div', { 'class': 'right', 'style': 'margin-top:0.75rem;' }, [
			E('button', {
				'class': 'btn cbi-button cbi-button-action',
				'click': function () { ui.hideModal(); openConsoleModal(name); }
			}, _('Open Container Console (Auto-Attach)')),
			' ',
			E('button', { 'class': 'btn', 'click': ui.hideModal }, _('Close'))
		])
	]);
}

function buildSummaryCards(ov) {
	const list = ov.containers || [];
	const running = list.filter(function (c) { return c.state === 'RUNNING'; }).length;

	return E('div', { 'class': 'pa200-grid' }, [
		E('div', { 'class': 'pa200-card' }, [
			E('div', { 'class': 'pa200-card-title' }, [
				E('span', {}, _('LXC Containers')),
				badge(ov.installed ? _('Ready') : _('Missing'), ov.installed ? 'ok' : 'crit')
			]),
			E('div', { 'class': 'pa200-kpi-val' }, running + ' / ' + list.length + ' ' + _('running')),
			E('div', { 'class': 'pa200-kpi-sub' }, _('Path: ') + (ov.lxc_path || '/srv/lxc') + ' · mips64 + O32')
		]),
		E('div', { 'class': 'pa200-card' }, [
			E('div', { 'class': 'pa200-card-title' }, [
				E('span', {}, _('Container Storage')),
				badge('SATA SSD', 'info')
			]),
			E('div', { 'class': 'pa200-kpi-val' }, fmtGb(ov.storage_avail_mb) + ' ' + _('free')),
			E('div', { 'class': 'pa200-kpi-sub' }, _('Total capacity: ') + fmtGb(ov.storage_total_mb))
		]),
		E('div', { 'class': 'pa200-card' }, [
			E('div', { 'class': 'pa200-card-title' }, [
				E('span', {}, _('Web Terminal (ttyd)')),
				badge(ov.ttyd_running ? _('RUNNING') : _('Stopped'), ov.ttyd_running ? 'ok' : 'muted')
			]),
			E('div', { 'class': 'pa200-kpi-sub' }, _('Click Console on any container for automatic ') + 'lxc-attach' + _(', or open host terminal below.')),
			E('div', { 'class': 'pa200-actions-bar', 'style': 'margin-top:0.3rem;' }, [
				E('a', { 'class': 'btn cbi-button cbi-button-action', 'href': L.url('admin/services/ttyd/ttyd') }, _('Open Host Terminal'))
			])
		])
	]);
}

function buildTable(ov, onAction, onRefresh) {
	const list = ov.containers || [];
	if (!list.length) {
		return E('div', { 'class': 'pa200-card' }, [
			E('div', { 'class': 'pa200-card-title' }, E('span', {}, _('Provisioned Containers'))),
			E('div', { 'class': 'pa200-kpi-sub' }, [
				_('No LXC containers created yet. Go to '),
				E('a', { 'href': L.url('admin/containers/create') }, _('Provision / Create')),
				_(' to deploy OpenWrt 24.10, Gentoo, Alpine, or a custom rootfs in one click.')
			])
		]);
	}

	const rows = list.map(function (c) {
		const isRun = c.state === 'RUNNING';
		const isFrz = c.state === 'FROZEN';
		const stCls = isRun ? 'ok' : (isFrz ? 'warn' : 'muted');

		const btns = [];
		if (!isRun && !isFrz) {
			btns.push(E('button', { 'class': 'btn cbi-button cbi-button-apply', 'click': function () { onAction(c.name, 'start'); } }, _('Start')));
		} else if (isFrz) {
			btns.push(E('button', { 'class': 'btn cbi-button cbi-button-apply', 'click': function () { onAction(c.name, 'unfreeze'); } }, _('Unfreeze')));
		} else {
			if (c.app && c.app.web_port && c.ips && c.ips.length) {
				const webUrl = (c.app.web_proto || 'http') + '://' + c.ips[0] + ':' + c.app.web_port + (c.app.web_path || '/');
				btns.push(E('a', {
					'class': 'btn cbi-button cbi-button-apply',
					'href': webUrl,
					'target': '_blank',
					'rel': 'noopener'
				}, _('Web UI')));
			}
			btns.push(E('button', { 'class': 'btn cbi-button cbi-button-apply', 'click': function () { openConsoleModal(c.name); } }, _('Console')));
			btns.push(E('button', { 'class': 'btn cbi-button cbi-button-action', 'click': function () { openExecModal(c.name); } }, _('Exec')));
			btns.push(E('button', { 'class': 'btn cbi-button cbi-button-action', 'click': function () { onAction(c.name, 'restart'); } }, _('Restart')));
			btns.push(E('button', { 'class': 'btn cbi-button', 'click': function () { onAction(c.name, 'freeze'); } }, _('Freeze')));
			btns.push(E('button', { 'class': 'btn cbi-button cbi-button-reset', 'click': function () { onAction(c.name, 'stop'); } }, _('Stop')));
		}

		btns.push(E('button', { 'class': 'btn cbi-button', 'click': function () { openConfigModal(c.name, onRefresh); } }, _('Config')));
		btns.push(E('button', {
			'class': 'btn cbi-button',
			'click': function () {
				const target = window.prompt(_('Clone container ') + c.name + _(' to new name:'), c.name + '-clone');
				if (target) onAction(c.name, 'clone', target.trim());
			}
		}, _('Clone')));
		btns.push(E('button', {
			'class': 'btn cbi-button cbi-button-reset',
			'click': function () {
				if (window.confirm(_('Permanently destroy container ') + c.name + _(' and all its data?'))) {
					onAction(c.name, 'destroy');
				}
			}
		}, _('Destroy')));

		return E('tr', { 'class': 'tr' }, [
			E('td', { 'class': 'td' }, [
				E('strong', {}, c.name),
				E('br'),
				badge(c.arch || 'mips64', 'info'),
				c.app && c.app.name ? ' ' : '',
				c.app && c.app.name ? badge(c.app.name, 'ok') : E('span', {})
			]),
			E('td', { 'class': 'td' }, [
				badge(c.state, stCls),
				c.pid ? E('div', { 'class': 'pa200-kpi-sub' }, 'PID ' + c.pid) : E('span', {})
			]),
			E('td', { 'class': 'td' }, [
				(c.ips && c.ips.length) ? E('code', {}, c.ips.join(', ')) : E('span', {}, '-'),
				E('div', { 'class': 'pa200-kpi-sub' }, c.bridge || 'br-lan')
			]),
			E('td', { 'class': 'td' }, [
				E('div', {}, (c.mem_use || '-') + ' / ' + (c.mem_limit || '∞')),
				E('div', { 'class': 'pa200-kpi-sub' }, 'CPU: ' + (c.cpus || '0-1'))
			]),
			E('td', { 'class': 'td' }, E('button', {
				'class': 'btn cbi-button',
				'click': function () { onAction(c.name, c.autostart ? 'autostart_off' : 'autostart_on'); }
			}, c.autostart ? _('ON') : _('OFF'))),
			E('td', { 'class': 'td' }, E('div', { 'class': 'pa200-svc-actions' }, btns))
		]);
	});

	return E('div', { 'class': 'pa200-card' }, [
		E('div', { 'class': 'pa200-card-title' }, [
			E('span', {}, _('Provisioned Containers (/srv/lxc)')),
			E('span', {}, list.length + _(' total'))
		]),
		E('table', { 'class': 'table' }, [
			E('tr', { 'class': 'tr table-titles' }, [
				E('th', { 'class': 'th' }, _('Container')),
				E('th', { 'class': 'th' }, _('State')),
				E('th', { 'class': 'th' }, _('IP / Bridge')),
				E('th', { 'class': 'th' }, _('Memory / CPU')),
				E('th', { 'class': 'th' }, _('Autostart')),
				E('th', { 'class': 'th' }, _('Actions'))
			])
		].concat(rows))
	]);
}

return view.extend({
	load: function () {
		return callLxcOverview();
	},

	render: function (initialOv) {
		const root = E('div', { 'class': 'pa200-wrap' });
		const bodyBox = E('div', { 'class': 'pa200-wrap' });

		function doAction(name, action, target) {
			return callLxcAction(name, action, target || '').then(function (res) {
				if (res && res.ok) {
					ui.addNotification(null, E('p', {}, res.message || (name + ': ' + action)), 'info');
				} else {
					ui.addNotification(null, E('p', {}, (res && res.error) || _('Action failed')), 'error');
				}
				return refresh();
			});
		}

		function update(ov) {
			ov = ov || {};
			const nodes = [buildSummaryCards(ov)];
			if (ov.provision && ov.provision.active) {
				nodes.push(E('div', { 'class': 'alert-message' }, [
					_('Container provisioning in progress: '),
					E('strong', {}, ov.provision.state),
					' — ',
					E('a', { 'href': L.url('admin/containers/create') }, _('View live log'))
				]));
			}
			nodes.push(buildTable(ov, doAction, refresh));
			dom.content(bodyBox, nodes);
		}

		function refresh() {
			return callLxcOverview().then(update);
		}

		root.appendChild(E('link', { 'rel': 'stylesheet', 'href': L.resource('pa200/pa200.css') }));
		root.appendChild(E('div', { 'class': 'pa200-header-bar' }, [
			E('div', { 'class': 'pa200-title-block' }, [
				E('h2', {}, _('PA-200 LXC Containers (v5.1.1)')),
				E('div', { 'class': 'pa200-subtitle' }, _('Native MIPS64 Big-Endian + MIPS32 O32 container host on Cavium CN6320'))
			]),
			E('div', { 'class': 'pa200-actions-bar' }, [
				E('a', { 'class': 'btn cbi-button cbi-button-apply', 'href': L.url('admin/containers/apps') }, _('App Store / Scripts')),
				E('a', { 'class': 'btn cbi-button cbi-button-action', 'href': L.url('admin/containers/create') }, _('+ Custom OS')),
				E('a', { 'class': 'btn cbi-button', 'href': L.url('admin/services/ttyd/ttyd') }, _('Web Terminal')),
				E('button', { 'class': 'btn cbi-button', 'click': refresh }, _('Refresh'))
			])
		]));
		root.appendChild(bodyBox);

		update(initialOv);
		poll.add(refresh, 5);

		return root;
	},

	handleSave: null,
	handleSaveApply: null,
	handleReset: null
});
