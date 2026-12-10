'use strict';
'require view';
'require uci';

return view.extend({
	load: function () {
		return uci.load('ttyd');
	},

	render: function () {
		var port = uci.get_first('ttyd', 'ttyd', 'port') || '7681';
		var ssl = uci.get_first('ttyd', 'ttyd', 'ssl') || '0';
		var url = uci.get_first('ttyd', 'ttyd', 'url_override');

		if (port === '0') {
			return E('div', { 'class': 'alert-message warning' },
				_('Random ttyd port (port=0) is not supported.<br />Change to a fixed port and try again.'));
		}

		// Match HTTPS when LuCI is served over HTTPS or when ttyd SSL is enabled to prevent Mixed Active Content blocks
		var proto = (ssl === '1' || window.location.protocol === 'https:') ? 'https' : 'http';
		var targetUrl = url || (proto + '://' + window.location.hostname + ':' + port);

		return E('div', {}, [
			E('div', { 'style': 'margin-bottom:0.5rem;display:flex;justify-content:space-between;align-items:center;flex-wrap:wrap;gap:0.5rem;' }, [
				E('span', { 'style': 'font-size:0.85rem;opacity:0.85;' },
					_('Terminal endpoint: ') + targetUrl + (proto === 'https' ? _(' (TLS enabled — if blank on first load, click the button to accept the self-signed certificate on port %s)').format(port) : '')
				),
				E('a', {
					'class': 'btn cbi-button cbi-button-action',
					'href': targetUrl,
					'target': '_blank',
					'rel': 'noopener'
				}, _('Open Terminal in New Tab'))
			]),
			E('iframe', {
				'src': targetUrl,
				'style': 'width:100%;min-height:540px;border:1px solid #30363d;border-radius:4px;resize:vertical;background:#000;'
			})
		]);
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
