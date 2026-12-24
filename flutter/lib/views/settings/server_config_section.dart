part of '../settings_page.dart';

class _ServerConfigSection extends StatefulWidget {
  const _ServerConfigSection();

  @override
  State<_ServerConfigSection> createState() => _ServerConfigSectionState();
}

class _ServerConfigSectionState extends State<_ServerConfigSection> {
  final _formKey = GlobalKey<FormState>();
  final _host = TextEditingController();
  final _port = TextEditingController();
  final _defaultModel = TextEditingController();
  final _maxBodyBytes = TextEditingController();
  final _browserBinaryPath = TextEditingController();
  final _allowedOrigin = TextEditingController();
  final _pushContact = TextEditingController();
  bool _secureCookie = false;
  bool _trustProxy = false;
  bool _loading = true;
  bool _saving = false;
  String _error = '';
  String _notice = '';
  String? _target;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _host.dispose();
    _port.dispose();
    _defaultModel.dispose();
    _maxBodyBytes.dispose();
    _browserBinaryPath.dispose();
    _allowedOrigin.dispose();
    _pushContact.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final state = context.read<AppState>();
    final target = state.activeServerId ?? '';
    _target = target;
    setState(() {
      _loading = true;
      _error = '';
      _notice = '';
    });
    try {
      final config = await state.api.serverConfig();
      if (!mounted || (state.activeServerId ?? '') != target) return;
      setState(() {
        _host.text = config.host;
        _port.text = '${config.port}';
        _defaultModel.text = config.defaultModel;
        _maxBodyBytes.text = '${config.maxBodyBytes}';
        _browserBinaryPath.text = config.browserBinaryPath ?? '';
        _allowedOrigin.text = config.allowedOrigin;
        _pushContact.text = config.pushContact ?? '';
        _secureCookie = config.secureCookie;
        _trustProxy = config.trustProxy;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || (state.activeServerId ?? '') != target) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final l = l10n(context);
    setState(() {
      _saving = true;
      _error = '';
      _notice = '';
    });
    try {
      final browserPath = _browserBinaryPath.text.trim();
      final restart = await context.read<AppState>().api.saveServerConfig({
        'host': _host.text.trim(),
        'port': int.parse(_port.text.trim()),
        'default_model': _defaultModel.text.trim(),
        'max_body_bytes': int.parse(_maxBodyBytes.text.trim()),
        'browser_binary_path': browserPath.isEmpty ? null : browserPath,
        'secure_cookie': _secureCookie,
        'trust_proxy': _trustProxy,
        'allowed_origin': _allowedOrigin.text.trim(),
        'push_contact': _pushContact.text.trim().isEmpty
            ? null
            : _pushContact.text.trim(),
      });
      if (!mounted) return;
      setState(() {
        _notice = restart ? l.serverConfigSavedRestart : l.serverConfigSaved;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = l10n(context);
    final isOwner = context.select<AppState, bool>((s) => s.isOwner);
    final target = context.select<AppState, String>(
      (s) => s.activeServerId ?? '',
    );
    final isLocal = context.select<AppState, bool>(
      (s) => s.multiServerState.activeProfile?.isLocal ?? false,
    );
    if (!isOwner || isLocal) return const SizedBox.shrink();
    if (_target != null && _target != target) {
      unawaited(Future.microtask(_load));
    }

    return _SectionCard(
      title: l.serverConfiguration,
      children: [
        if (_loading)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          )
        else
          Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l.serverConfigHint,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  key: const Key('server_config_host'),
                  controller: _host,
                  decoration: InputDecoration(labelText: l.setupHost),
                  validator: (value) =>
                      value == null || value.trim().isEmpty ? l.required : null,
                  enabled: !_saving,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('server_config_port'),
                  controller: _port,
                  decoration: InputDecoration(labelText: l.setupPort),
                  keyboardType: TextInputType.number,
                  validator: (value) {
                    final port = int.tryParse(value?.trim() ?? '');
                    return port == null || port < 1 || port > 65535
                        ? l.setupInvalidPort
                        : null;
                  },
                  enabled: !_saving,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('server_config_default_model'),
                  controller: _defaultModel,
                  decoration: InputDecoration(labelText: l.setupDefaultModel),
                  validator: (value) =>
                      value == null || value.trim().isEmpty ? l.required : null,
                  enabled: !_saving,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('server_config_max_body_bytes'),
                  controller: _maxBodyBytes,
                  decoration: InputDecoration(labelText: l.setupMaxBodyBytes),
                  keyboardType: TextInputType.number,
                  validator: (value) {
                    final size = int.tryParse(value?.trim() ?? '');
                    return size == null || size < 1048576 || size > 1073741824
                        ? l.setupInvalidMaxBodyBytes
                        : null;
                  },
                  enabled: !_saving,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('server_config_browser_binary'),
                  controller: _browserBinaryPath,
                  decoration: InputDecoration(
                    labelText: l.setupBrowserBinaryPath,
                  ),
                  enabled: !_saving,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('server_config_allowed_origin'),
                  controller: _allowedOrigin,
                  decoration: InputDecoration(labelText: l.setupAllowedOrigin),
                  enabled: !_saving,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('server_config_push_contact'),
                  controller: _pushContact,
                  decoration: InputDecoration(labelText: l.setupPushContact),
                  validator: (value) =>
                      value == null || value.trim().isEmpty ? l.required : null,
                  enabled: !_saving,
                ),
                SwitchListTile(
                  key: const Key('server_config_secure_cookie'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(l.setupSecureCookie),
                  value: _secureCookie,
                  onChanged: _saving
                      ? null
                      : (value) => setState(() => _secureCookie = value),
                ),
                SwitchListTile(
                  key: const Key('server_config_trust_proxy'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(l.setupTrustProxy),
                  value: _trustProxy,
                  onChanged: _saving
                      ? null
                      : (value) => setState(() => _trustProxy = value),
                ),
                if (_error.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    _error,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ],
                if (_notice.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    _notice,
                    style: TextStyle(color: theme.colorScheme.primary),
                  ),
                ],
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton.tonal(
                    key: const Key('server_config_save'),
                    onPressed: _saving ? null : () => unawaited(_save()),
                    child: _saving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(l.save),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
