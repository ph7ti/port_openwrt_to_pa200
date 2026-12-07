'use strict';
'require view';
'require fs';
'require ui';
'require uci';
'require rpc';
'require form';
'require dom';

var callBlockDevices, callMountPoints, callBlockDetect, callSwapfileStatus, callConfigureSwapfile;

callBlockDevices = rpc.declare({
	object: 'luci',
	method: 'getBlockDevices',
	expect: { '': {} }
});

callMountPoints = rpc.declare({
	object: 'luci',
	method: 'getMountPoints',
	expect: { result: [] }
});

callBlockDetect = rpc.declare({
	object: 'luci',
	method: 'setBlockDetect',
	expect: { result: false }
});

callSwapfileStatus = rpc.declare({
	object: 'luci.pa200',
	method: 'getSwapfileStatus',
	expect: {}
});

callConfigureSwapfile = rpc.declare({
	object: 'luci.pa200',
	method: 'configureSwapfile',
	params: ['enabled', 'size_mb'],
	expect: {}
});

function device_textvalue(devices, section_id) {
	var v = (uci.get('fstab', section_id, 'uuid') || '').toLowerCase(),
	    e = Object.keys(devices).filter(function(dev) { return (devices[dev].uuid || '-').toLowerCase() == v })[0];

	if (v) {
		this.section.devices[section_id] = devices[e];

		if (e && devices[e].size)
			return E('span', 'UUID: %h (%s, %1024.2mB)'.format(v, devices[e].dev, devices[e].size));
		else if (e)
			return E('span', 'UUID: %h (%s)'.format(v, devices[e].dev));
		else
			return E('span', 'UUID: %h (<em>%s</em>)'.format(v, _('not present')));
	}

	v = uci.get('fstab', section_id, 'label');
	e = Object.keys(devices).filter(function(dev) { return devices[dev].label == v })[0];

	if (v) {
		this.section.devices[section_id] = this.section.devices[section_id] || devices[e];

		if (e && devices[e].size)
			return E('span', 'Label: %h (%s, %1024.2mB)'.format(v, devices[e].dev, devices[e].size));
		else if (e)
			return E('span', 'Label: %h (%s)'.format(v, devices[e].dev));
		else
			return E('span', 'Label: %h (<em>%s</em>)'.format(v, _('not present')));
	}

	v = uci.get('fstab', section_id, 'device');
	e = Object.keys(devices).filter(function(dev) { return devices[dev].dev == v })[0];

	if (v) {
		this.section.devices[section_id] = this.section.devices[section_id] || devices[e];

		if (e && devices[e].size)
			return E('span', '%h (%1024.2mB)'.format(v, devices[e].size));
		else if (e)
			return E('span', '%h'.format(v));
		else
			return E('span', '%h (<em>%s</em>)'.format(v, _('not present')));
	}
}

return view.extend({
	handleDetect: function(m, ev) {
		return callBlockDetect()
			.then(L.bind(uci.unload, uci, 'fstab'))
			.then(L.bind(m.render, m));
	},

	handleMountAll: function(m, ev) {
		return fs.exec('/sbin/block', ['mount'])
			.then(function(res) {
				if (res.code != 0)
					ui.addNotification(null, E('p', _('The <em>block mount</em> command failed with code %d').format(res.code)));
			})
			.then(L.bind(uci.unload, uci, 'fstab'))
			.then(L.bind(m.render, m));
	},

	handleUmount: function(m, path, ev) {
		return fs.exec('/bin/umount', [path])
			.then(L.bind(uci.unload, uci, 'fstab'))
			.then(L.bind(m.render, m))
			.catch(function(e) { ui.addNotification(null, E('p', e.message)) });
	},

	load: function() {
		return Promise.all([
			callBlockDevices(),
			fs.lines('/proc/filesystems'),
			fs.lines('/etc/filesystems'),
			L.resolveDefault(fs.stat('/usr/sbin/e2fsck'), null),
			L.resolveDefault(fs.stat('/usr/sbin/fsck.f2fs'), null),
			L.resolveDefault(fs.stat('/usr/sbin/fsck.fat'), null),
			L.resolveDefault(fs.stat('/usr/bin/btrfsck'), null),
			L.resolveDefault(fs.stat('/usr/bin/ntfsfix'), null),
			uci.load('fstab'),
			L.resolveDefault(callSwapfileStatus(), {})
		]);
	},

	render: function(results) {
		var devices = results[0],
		    procfs = results[1],
		    etcfs = results[2],
		    initSwap = results[9] || {},
		    m, s, o;

		var filesystems = {};

		for (var i = 0; i < procfs.length; i++)
			if (procfs[i].match(/\S/) && !procfs[i].match(/^nodev\t/))
				filesystems[procfs[i].trim()] = true;

		for (var i = 0; i < etcfs.length; i++)
			if (etcfs[i].match(/\S/))
				filesystems[etcfs[i].trim()] = true;

		filesystems = Object.keys(filesystems).sort();

		if (!uci.sections('fstab', 'global').length)
			uci.add('fstab', 'global');

		m = new form.Map('fstab', _('Mount Points'));

		s = m.section(form.TypedSection, 'global', _('Global Settings'));
		s.addremove = false;
		s.anonymous = true;

		o = s.option(form.Button, '_detect', _('Generate Config'), _('Find all currently attached filesystems and swap and replace configuration with defaults based on what was detected'));
		o.onclick = this.handleDetect.bind(this, m);
		o.inputstyle = 'reload';

		o = s.option(form.Button, '_mountall', _('Mount attached devices'), _('Attempt to enable configured mount points for attached devices'));
		o.onclick = this.handleMountAll.bind(this, m);
		o.inputstyle = 'reload';

		o = s.option(form.Flag, 'anon_swap', _('Anonymous Swap'), _('Mount swap not specifically configured'));
		o.default = o.disabled;
		o.rmempty = false;

		o = s.option(form.Flag, 'anon_mount', _('Anonymous Mount'), _('Mount filesystems not specifically configured'));
		o.default = o.disabled;
		o.rmempty = false;

		o = s.option(form.Flag, 'auto_swap', _('Automount Swap'), _('Automatically mount swap on hotplug'));
		o.default = o.enabled;
		o.rmempty = false;

		o = s.option(form.Flag, 'auto_mount', _('Automount Filesystem'), _('Automatically mount filesystems on hotplug'));
		o.default = o.enabled;
		o.rmempty = false;

		o = s.option(form.Flag, 'check_fs', _('Check filesystems before mount'), _('Automatically check filesystem for errors before mounting'));
		o.default = o.disabled;
		o.rmempty = false;

		// Mount status table
		o = s.option(form.DummyValue, '_mtab');

		o.load = function(section_id) {
			return callMountPoints().then(L.bind(function(mounts) {
				this.mounts = mounts;
			}, this));
		};

		o.render = L.bind(function(view, section_id) {
			var table = E('table', { 'class': 'table' }, [
				E('tr', { 'class': 'tr table-titles' }, [
					E('th', { 'class': 'th' }, _('Filesystem')),
					E('th', { 'class': 'th' }, _('Mount Point')),
					E('th', { 'class': 'th center' }, _('Available')),
					E('th', { 'class': 'th center' }, _('Used')),
					E('th', { 'class': 'th' }, _('Unmount'))
				])
			]);

			var rows = [];

			for (var i = 0; i < this.mounts.length; i++) {
				var used = this.mounts[i].size - this.mounts[i].free,
				    umount = true;

				if (/^\/(overlay|rom|tmp(?:\/.+)?|dev(?:\/.+)?|)$/.test(this.mounts[i].mount))
					umount = false;

				rows.push([
					this.mounts[i].device,
					this.mounts[i].mount,
					'%1024.2mB / %1024.2mB'.format(this.mounts[i].avail, this.mounts[i].size),
					'%.2f%% (%1024.2mB)'.format(100 / this.mounts[i].size * used, used),
					umount ? E('button', {
						'class': 'btn cbi-button-remove',
						'click': ui.createHandlerFn(view, 'handleUmount', m, this.mounts[i].mount),
						'disabled': this.map.readonly || null
					}, [ _('Unmount') ]) : '-'
				]);
			}

			cbi_update_table(table, rows, E('em', _('Unable to obtain mount information')));

			return E([], [ E('h3', _('Mounted file systems')), table ]);
		}, o, this);

		// Mounts
		s = m.section(form.GridSection, 'mount', _('Mount Points'), _('Mount Points define at which point a memory device will be attached to the filesystem'));
		s.modaltitle = _('Mount Points - Mount Entry');
		s.anonymous = true;
		s.addremove = true;
		s.sortable  = true;
		s.devices   = {};

		s.renderHeaderRows = function(/* ... */) {
			var trEls = form.GridSection.prototype.renderHeaderRows.apply(this, arguments);
			return trEls.childNodes[0];
		};

		s.tab('general', _('General Settings'));
		s.tab('advanced', _('Advanced Settings'));

		o = s.taboption('general', form.Flag, 'enabled', _('Enabled'));
		o.rmempty  = false;
		o.default = true;
		o.editable = true;

		o = s.taboption('general', form.DummyValue, '_device', _('Device'));
		o.rawhtml   = true;
		o.modalonly = false;
		o.write = function() {};
		o.remove = function() {};
		o.textvalue = device_textvalue.bind(o, devices);

		o = s.taboption('general', form.Value, 'uuid', _('UUID'), _('If specified, mount the device by its UUID instead of a fixed device node'));
		o.modalonly = true;
		o.value('', _('-- match by uuid --'));

		var devs = Object.keys(devices).sort();
		for (var i = 0; i < devs.length; i++) {
			var dev = devices[devs[i]];
			if (dev.uuid && dev.size)
				o.value(dev.uuid, '%s (%s, %1024.2mB)'.format(dev.uuid, dev.dev, dev.size));
			else if (dev.uuid)
				o.value(dev.uuid, '%s (%s)'.format(dev.uuid, dev.dev));
		}

		o = s.taboption('general', form.Value, 'label', _('Label'), _('If specified, mount the device by the partition label instead of a fixed device node'));
		o.modalonly = true;
		o.depends('uuid', '');
		o.value('', _('-- match by label --'));

		for (var i = 0; i < devs.length; i++) {
			var dev = devices[devs[i]];
			if (dev.label && dev.size)
				o.value(dev.label, '%s (%s, %1024.2mB)'.format(dev.label, dev.dev, dev.size));
			else if (dev.label)
				o.value(dev.label, '%s (%s)'.format(dev.label, dev.dev));
		}

		o = s.taboption('general', form.Value, 'device', _('Device'), _('The device file of the memory or partition (<abbr title="for example">e.g.</abbr> <code>/dev/sda1</code>)'));
		o.modalonly = true;
		o.depends({ uuid: '', label: '' });

		for (var i = 0; i < devs.length; i++) {
			var dev = devices[devs[i]];
			if (dev.size)
				o.value(dev.dev, '%s (%1024.2mB)'.format(dev.dev, dev.size));
			else
				o.value(dev.dev);
		}

		o = s.taboption('general', form.Value, 'target', _('Mount point'), _('Specifies the directory the device is attached to'));
		o.value('/', _('Use as root filesystem (/)'));
		o.value('/overlay', _('Use as external overlay (/overlay)'));
		o.rmempty = false;

		o = s.taboption('general', form.DummyValue, '__notice', _('Root preparation'));
		o.depends('target', '/');
		o.modalonly = true;
		o.rawhtml = true;
		o.default = '' +
			'<p>%s</p>'.format(_('Make sure to clone the root filesystem using something like the commands below:')) +
			'<pre>' +
				'mkdir -p /tmp/introot\n' +
				'mkdir -p /tmp/extroot\n' +
				'mount --bind / /tmp/introot\n' +
				'mount /dev/sda1 /tmp/extroot\n' +
				'tar -C /tmp/introot -cvf - . | tar -C /tmp/extroot -xf -\n' +
				'umount /tmp/introot\n' +
				'umount /tmp/extroot\n' +
			'</pre>';

		o = s.taboption('advanced', form.ListValue, 'fstype', _('Filesystem'));

		o.textvalue = function(section_id) {
			var dev = this.section.devices[section_id],
			    text = this.cfgvalue(section_id) || 'auto';

			if (dev && dev.type && dev.type != text)
				text += ' (%s)'.format(dev.type);

			return text;
		};

		o.value('', 'auto');

		for (var i = 0; i < filesystems.length; i++)
			o.value(filesystems[i]);

		o = s.taboption('advanced', form.Value, 'options', _('Mount options'), _('See "mount" manpage for details'));
		o.textvalue = function(section_id) { return this.cfgvalue(section_id) || 'defaults' };
		o.placeholder = 'defaults';

		// Build PA-200 Swapfile Section (replaces raw block-device SWAP selection)
		var swapStatusLine = E('div', { 'style': 'margin-bottom:0.75rem;' });
		var swapFeedback = E('div', {});
		var swapEnabledChk = E('input', { 'type': 'checkbox' });
		swapEnabledChk.checked = !!(initSwap.enabled || initSwap.active);

		var swapSizeIn = E('input', {
			'type': 'number',
			'class': 'cbi-input-text',
			'min': '64',
			'max': String(Math.min(8192, initSwap.max_safe_mb || 8192)),
			'step': '64',
			'value': String(initSwap.configured_mb || 1024),
			'style': 'width:10rem;'
		});

		var swapApplyBtn = E('button', {
			'class': 'btn cbi-button cbi-button-apply',
			'type': 'button'
		}, _('Apply Swapfile'));

		var swapPollTimer = null;

		function renderSwapStatus(st) {
			st = st || {};
			var maxSafe = Math.min(8192, st.max_safe_mb || 8192);
			swapSizeIn.max = String(maxSafe);

			var statusText;
			if (st.busy) {
				statusText = _('Applying swapfile changes...');
			} else if (st.active) {
				statusText = _('Active: ') + (st.active_size_mb || st.file_size_mb) + ' MB (' + (st.active_used_mb || 0) + ' MB ' + _('used') + ') · ' + (st.path || '/swapfile');
			} else {
				statusText = _('Disabled (no active swapfile)');
			}

			dom.content(swapStatusLine, [
				E('strong', {}, _('Current Status: ')),
				E('span', {}, statusText),
				E('div', { 'class': 'cbi-value-description', 'style': 'margin-top:0.2rem;' },
					_('Available space on root SSD (/): ') + (st.disk_avail_mb || 0) + ' MB · ' +
					_('Maximum safe swapfile size: ') + maxSafe + ' MB')
			]);
		}

		function stopSwapPoll() {
			if (swapPollTimer) {
				window.clearInterval(swapPollTimer);
				swapPollTimer = null;
			}
		}

		function pollSwap() {
			stopSwapPoll();
			swapPollTimer = window.setInterval(function() {
				callSwapfileStatus().then(function(st) {
					renderSwapStatus(st);
					if (st && st.busy) return;
					stopSwapPoll();
					swapApplyBtn.disabled = false;
					var msg = (st && st.log) ? st.log.trim() : '';
					if (st && String(st.state || '').indexOf('done:') === 0) {
						dom.content(swapFeedback, E('div', { 'class': 'alert-message' }, msg || _('Swapfile updated successfully.')));
						ui.addNotification(null, E('p', {}, msg || _('Swapfile updated successfully.')), 'info');
					} else if (st && String(st.state || '').indexOf('error:') === 0) {
						dom.content(swapFeedback, E('div', { 'class': 'alert-message warning' }, msg || _('Swapfile configuration failed.')));
						ui.addNotification(null, E('p', {}, msg || _('Swapfile configuration failed.')), 'error');
					}
				}).catch(function() {});
			}, 1500);
		}

		swapApplyBtn.addEventListener('click', function() {
			var en = swapEnabledChk.checked ? 1 : 0;
			var sz = parseInt(swapSizeIn.value, 10) || 1024;
			swapApplyBtn.disabled = true;
			dom.content(swapFeedback, E('div', { 'class': 'alert-message' },
				en ? (_('Allocating and activating ') + sz + ' MB /swapfile...') : _('Disabling and removing /swapfile...')));

			callConfigureSwapfile(en, sz).then(function(res) {
				if (res && res.ok) {
					pollSwap();
				} else {
					swapApplyBtn.disabled = false;
					var err = (res && res.error) || _('Failed to configure swapfile.');
					dom.content(swapFeedback, E('div', { 'class': 'alert-message warning' }, err));
					ui.addNotification(null, E('p', {}, err), 'error');
				}
			}).catch(function(err) {
				swapApplyBtn.disabled = false;
				dom.content(swapFeedback, E('div', { 'class': 'alert-message warning' }, String(err)));
			});
		});

		var presetBtns = [512, 1024, 2048, 4096].map(function(mb) {
			return E('button', {
				'type': 'button',
				'class': 'btn cbi-button',
				'style': 'margin-left:0.35rem;',
				'click': function() {
					swapEnabledChk.checked = true;
					swapSizeIn.value = String(mb);
				}
			}, mb >= 1024 ? (mb / 1024) + ' GB' : mb + ' MB');
		});

		var swapSection = E('div', { 'class': 'cbi-section', 'id': 'pa200-swapfile-section' }, [
			E('h3', {}, _('SWAP (Swapfile)')),
			E('div', { 'class': 'cbi-section-descr' },
				_('SWAP is managed safely via a persistent swapfile (/swapfile) on the internal SSD instead of formatting a raw block device. Define only whether SWAP is enabled and the desired size in MB.')),
			E('div', { 'class': 'cbi-section-node' }, [
				E('div', { 'class': 'cbi-value' }, [
					E('label', { 'class': 'cbi-value-title' }, _('Swapfile Status')),
					E('div', { 'class': 'cbi-value-field' }, [swapStatusLine, swapFeedback])
				]),
				E('div', { 'class': 'cbi-value' }, [
					E('label', { 'class': 'cbi-value-title' }, _('Enable Swapfile')),
					E('div', { 'class': 'cbi-value-field' }, [
						E('label', {}, [swapEnabledChk, ' ', _('Create and automatically activate /swapfile on boot')])
					])
				]),
				E('div', { 'class': 'cbi-value' }, [
					E('label', { 'class': 'cbi-value-title' }, _('Swapfile Size (MB)')),
					E('div', { 'class': 'cbi-value-field' }, [
						swapSizeIn,
						E('span', { 'style': 'margin-left:0.35rem;' }, 'MB')
					].concat(presetBtns).concat([
						E('div', { 'class': 'cbi-value-description' }, _('Allowed range: 64 MB to 8192 MB (always preserves at least 512 MB free on /).'))
					]))
				]),
				E('div', { 'class': 'cbi-value' }, [
					E('label', { 'class': 'cbi-value-title' }, ''),
					E('div', { 'class': 'cbi-value-field' }, [swapApplyBtn])
				])
			])
		]);

		renderSwapStatus(initSwap);
		if (initSwap.busy) {
			swapApplyBtn.disabled = true;
			pollSwap();
		}

		return m.render().then(function(mapEl) {
			mapEl.appendChild(swapSection);
			return mapEl;
		});
	}
});
