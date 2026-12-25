part of '../settings_page.dart';

class _LocalWebuiSection extends StatefulWidget {
  const _LocalWebuiSection();

  @override
  State<_LocalWebuiSection> createState() => _LocalWebuiSectionState();
}

class _LocalWebuiSectionState extends State<_LocalWebuiSection> {
  final _port = TextEditingController();
  LocalWebuiStatus? _status;
  bool _loading = true;
  bool _busy = false;
  bool _wasLocal = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_load());
    });
  }

  @override
  void dispose() {
    _port.dispose();
    super.dispose();
  }

  bool get _localActive =>
      context.read<AppState>().multiServerState.activeProfile?.isLocal == true;

  Future<void> _load() async {
    if (!_localActive) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      final status = await context.read<AppState>().api.localWebuiStatus();
      if (!mounted) return;
      if (!_localActive) {
        setState(() => _loading = false);
        return;
      }
      setState(() {
        _status = status;
        _port.text = '${status.port}';
        _loading = false;
        _error = '';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  Future<void> _save(bool enabled) async {
    final port = int.tryParse(_port.text.trim());
    final l = l10n(context);
    if (port == null || port < 1 || port > 65535) {
      setState(() => _error = l.setupInvalidPort);
      return;
    }
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      final status = await context.read<AppState>().api.saveLocalWebui(
        enabled: enabled,
        port: port,
      );
      if (!mounted) return;
      setState(() => _status = status);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editPassword(bool hasPassword) async {
    final api = context.read<AppState>().api;
    final changed = await showDialog<bool>(
      context: context,
      builder: (_) =>
          _LocalWebuiPasswordDialog(hasPassword: hasPassword, api: api),
    );
    if (changed == true) await _load();
  }

  Future<String?> _totpProof({
    required String title,
    String? message,
    required String confirmLabel,
  }) {
    return showDialog<String>(
      context: context,
      builder: (context) => _TotpProofDialog(
        title: title,
        message: message,
        confirmLabel: confirmLabel,
      ),
    );
  }

  Future<void> _enableTotp() async {
    final l = l10n(context);
    final proof = await _totpProof(
      title: l.enable2fa,
      confirmLabel: l.enable2fa,
    );
    if (proof != null && proof.trim().isNotEmpty && mounted) {
      await context.read<AppState>().openTotpSetup(proof.trim());
    }
  }

  Future<void> _disableTotp() async {
    final l = l10n(context);
    final proof = await _totpProof(
      title: l.disable2faTitle,
      message: l.disable2faConfirmation,
      confirmLabel: l.disable2fa,
    );
    if (proof != null && proof.trim().isNotEmpty && mounted) {
      await context.read<AppState>().disableTotp(proof.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    final isLocal = context.select<AppState, bool>(
      (s) => s.multiServerState.activeProfile?.isLocal ?? false,
    );
    if (isLocal && !_wasLocal && !_loading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_localActive) return;
        setState(() => _loading = true);
        unawaited(_load());
      });
    }
    _wasLocal = isLocal;
    if (!isLocal) return const SizedBox.shrink();
    final l = l10n(context);
    final theme = Theme.of(context);
    final totpEnabled = context.select<AppState, bool>(
      (s) => s.user?.totpEnabled ?? false,
    );
    final status = _status;

    return _SectionCard(
      title: l.localWebuiTitle,
      children: [
        Text(
          l.localWebuiHint,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 16),
        if (_loading)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (status == null) ...[
          if (_error.isNotEmpty)
            Text(_error, style: TextStyle(color: theme.colorScheme.error)),
          const SizedBox(height: 8),
          OutlinedButton(
            key: const Key('local_webui_retry'),
            onPressed: () {
              setState(() => _loading = true);
              unawaited(_load());
            },
            child: Text(l.retry),
          ),
        ] else ...[
          _SettingsRow(
            label: l.password,
            value: status.passwordSet ? l.enabled : l.disabled,
            trailing: OutlinedButton(
              key: const Key('local_webui_password'),
              onPressed: _busy
                  ? null
                  : () => unawaited(_editPassword(status.passwordSet)),
              child: Text(
                status.passwordSet ? l.changePassword : l.setPassword,
              ),
            ),
          ),
          const Divider(),
          _SettingsRow(
            label: l.twoFactorAuthentication,
            value: totpEnabled ? l.enabled : l.disabled,
            trailing: OutlinedButton(
              key: const Key('local_webui_totp'),
              onPressed: _busy || !status.passwordSet
                  ? null
                  : () =>
                        unawaited(totpEnabled ? _disableTotp() : _enableTotp()),
              child: Text(totpEnabled ? l.disable2fa : l.enable2fa),
            ),
          ),
          const Divider(),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextFormField(
                  key: const Key('local_webui_port'),
                  controller: _port,
                  decoration: InputDecoration(labelText: l.localWebuiPort),
                  keyboardType: TextInputType.number,
                  enabled: !_busy,
                ),
              ),
              const SizedBox(width: 12),
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: FilledButton.tonal(
                  key: const Key('local_webui_apply_port'),
                  onPressed: _busy
                      ? null
                      : () => unawaited(_save(status.enabled)),
                  child: Text(l.apply),
                ),
              ),
            ],
          ),
          if (!status.passwordSet || !totpEnabled) ...[
            const SizedBox(height: 12),
            Text(
              l.localWebuiPasswordNeeded,
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ],
          SwitchListTile(
            key: const Key('local_webui_enabled'),
            contentPadding: EdgeInsets.zero,
            title: Text(l.localWebuiEnable),
            subtitle: status.enabled && status.running
                ? Text(l.localWebuiRunningAt(status.port))
                : null,
            value: status.enabled,
            onChanged: _busy || !status.passwordSet || !totpEnabled
                ? null
                : (value) => unawaited(_save(value)),
          ),
          if (_error.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(_error, style: TextStyle(color: theme.colorScheme.error)),
          ],
        ],
      ],
    );
  }
}

class _LocalWebuiPasswordDialog extends StatefulWidget {
  const _LocalWebuiPasswordDialog({
    required this.hasPassword,
    required this.api,
  });

  final bool hasPassword;
  final ApiService api;

  @override
  State<_LocalWebuiPasswordDialog> createState() =>
      _LocalWebuiPasswordDialogState();
}

class _LocalWebuiPasswordDialogState extends State<_LocalWebuiPasswordDialog> {
  final _formKey = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.api.changePassword(
        currentPassword: _current.text,
        newPassword: _password.text,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '$e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    return AlertDialog(
      title: Text(widget.hasPassword ? l.changePassword : l.setPassword),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.hasPassword) ...[
              TextFormField(
                controller: _current,
                decoration: InputDecoration(labelText: l.currentPassword),
                obscureText: true,
                enabled: !_busy,
                validator: (v) => v == null || v.isEmpty ? l.required : null,
              ),
              const SizedBox(height: 12),
            ],
            TextFormField(
              key: const Key('local_webui_new_password'),
              controller: _password,
              decoration: InputDecoration(labelText: l.newPassword),
              obscureText: true,
              enabled: !_busy,
              validator: (v) {
                if (v == null || v.isEmpty) return l.required;
                if (v.length < 12) return l.atLeast12Characters;
                return null;
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: const Key('local_webui_confirm_password'),
              controller: _confirm,
              decoration: InputDecoration(labelText: l.confirmNewPassword),
              obscureText: true,
              enabled: !_busy,
              validator: (v) =>
                  v != _password.text ? l.passwordsDoNotMatch : null,
              onFieldSubmitted: (_) => unawaited(_submit()),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: Text(l.cancel),
        ),
        FilledButton(
          onPressed: _busy ? null : () => unawaited(_submit()),
          child: _busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(l.save),
        ),
      ],
    );
  }
}
