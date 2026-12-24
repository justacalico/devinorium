import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n.dart';
import '../models/models.dart';
import '../state/app_state.dart';

class SetupWizard extends StatefulWidget {
  const SetupWizard({super.key});

  @override
  State<SetupWizard> createState() => _SetupWizardState();
}

class _SetupWizardState extends State<SetupWizard> {
  final _accountFormKey = GlobalKey<FormState>();
  final _configFormKey = GlobalKey<FormState>();
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _confirmPassword = TextEditingController();
  final _host = TextEditingController();
  final _port = TextEditingController();
  final _defaultModel = TextEditingController();
  final _maxBodyBytes = TextEditingController();
  final _browserBinaryPath = TextEditingController();
  final _allowedOrigin = TextEditingController();
  final _pushContact = TextEditingController();
  bool _secureCookie = false;
  bool _trustProxy = false;
  bool _loading = false;
  bool _configLoadFailed = false;
  bool _restartRequired = false;
  int _step = 0;
  String _error = '';

  @override
  void initState() {
    super.initState();
    final status = context.read<AppState>().setupStatus;
    _step = status?.needsOwnerAccount == true ? 0 : 1;
    if (_step == 1) unawaited(_loadConfig());
  }

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    _confirmPassword.dispose();
    _host.dispose();
    _port.dispose();
    _defaultModel.dispose();
    _maxBodyBytes.dispose();
    _browserBinaryPath.dispose();
    _allowedOrigin.dispose();
    _pushContact.dispose();
    super.dispose();
  }

  Future<void> _loadConfig() async {
    setState(() {
      _loading = true;
      _configLoadFailed = false;
    });
    try {
      final config = await context.read<AppState>().api.serverConfig();
      if (!mounted) return;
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
        _error = '';
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = '$e';
          _configLoadFailed = true;
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _createAccount() async {
    if (!_accountFormKey.currentState!.validate()) return;
    setState(() {
      _loading = true;
      _error = '';
    });
    final error = await context.read<AppState>().createSetupOwner(
      username: _username.text,
      password: _password.text,
    );
    if (!mounted) return;
    if (error != null) {
      setState(() {
        _error = error;
        _loading = false;
      });
      return;
    }
    setState(() => _step = 1);
    await _loadConfig();
  }

  Future<void> _finish() async {
    if (!_configFormKey.currentState!.validate()) return;
    setState(() {
      _loading = true;
      _error = '';
    });
    try {
      final browserPath = _browserBinaryPath.text.trim();
      final pushContact = _pushContact.text.trim();
      final restart = await context.read<AppState>().finishSetup({
        'host': _host.text.trim(),
        'port': int.parse(_port.text.trim()),
        'default_model': _defaultModel.text.trim(),
        'max_body_bytes': int.parse(_maxBodyBytes.text.trim()),
        'browser_binary_path': browserPath.isEmpty ? null : browserPath,
        'secure_cookie': _secureCookie,
        'trust_proxy': _trustProxy,
        'allowed_origin': _allowedOrigin.text.trim(),
        'push_contact': pushContact.isEmpty ? null : pushContact,
      });
      if (!mounted) return;
      if (restart) {
        setState(() => _restartRequired = true);
      } else {
        context.read<AppState>().closeDialog();
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = l10n(context);
    final status = context.select<AppState, SetupStatus?>((s) => s.setupStatus);

    return Stack(
      children: [
        ModalBarrier(
          color: theme.colorScheme.scrim.withValues(alpha: 0.45),
          dismissible: false,
        ),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Card(
              margin: const EdgeInsets.all(24),
              elevation: 3,
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: SingleChildScrollView(
                  child: _restartRequired
                      ? _buildRestart(theme, l)
                      : _step == 0
                      ? _buildAccount(theme, l)
                      : _buildConfig(theme, l, status),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAccount(ThemeData theme, AppLocalizations l) {
    return Form(
      key: _accountFormKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l.setupTitle, style: theme.textTheme.headlineSmall),
          const SizedBox(height: 20),
          Text(l.setupAccountTitle, style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(l.setupAccountBody),
          const SizedBox(height: 16),
          TextFormField(
            key: const Key('setup_username'),
            controller: _username,
            decoration: InputDecoration(labelText: l.username),
            validator: (value) =>
                value == null || value.trim().isEmpty ? l.required : null,
            enabled: !_loading,
            autofocus: true,
            textInputAction: TextInputAction.next,
          ),
          const SizedBox(height: 12),
          TextFormField(
            key: const Key('setup_password'),
            controller: _password,
            decoration: InputDecoration(
              labelText: l.password,
              helperText: l.atLeast12Characters,
            ),
            obscureText: true,
            validator: (value) {
              if (value == null || value.isEmpty) return l.required;
              return value.length < 12 ? l.atLeast12Characters : null;
            },
            enabled: !_loading,
            textInputAction: TextInputAction.next,
          ),
          const SizedBox(height: 12),
          TextFormField(
            key: const Key('setup_confirm_password'),
            controller: _confirmPassword,
            decoration: InputDecoration(labelText: l.confirmNewPassword),
            obscureText: true,
            validator: (value) {
              if (value == null || value.isEmpty) return l.required;
              return value == _password.text ? null : l.passwordsDoNotMatch;
            },
            enabled: !_loading,
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => unawaited(_createAccount()),
          ),
          if (_error.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(_error, style: TextStyle(color: theme.colorScheme.error)),
          ],
          const SizedBox(height: 20),
          FilledButton(
            key: const Key('setup_create_account'),
            onPressed: _loading ? null : () => unawaited(_createAccount()),
            child: _buttonChild(l.setupCreateAccountAndContinue),
          ),
        ],
      ),
    );
  }

  Widget _buildConfig(
    ThemeData theme,
    AppLocalizations l,
    SetupStatus? status,
  ) {
    if (_loading && _host.text.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(32),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return Form(
      key: _configFormKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l.setupTitle, style: theme.textTheme.headlineSmall),
          const SizedBox(height: 20),
          if (status?.legacyEnvDetected == true) ...[
            _Notice(text: l.setupLegacyDetected),
            const SizedBox(height: 8),
          ],
          if (status?.legacyDatabaseCopied == true &&
              status?.legacyDatabasePath != null) ...[
            _Notice(
              text: l.setupLegacyDatabaseCopied(status!.legacyDatabasePath!),
            ),
            const SizedBox(height: 8),
          ],
          Text(l.setupNetworkTitle, style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(l.setupNetworkBody),
          const SizedBox(height: 16),
          TextFormField(
            key: const Key('setup_host'),
            controller: _host,
            decoration: InputDecoration(labelText: l.setupHost),
            validator: (value) =>
                value == null || value.trim().isEmpty ? l.required : null,
            enabled: !_loading,
          ),
          const SizedBox(height: 12),
          TextFormField(
            key: const Key('setup_port'),
            controller: _port,
            decoration: InputDecoration(labelText: l.setupPort),
            keyboardType: TextInputType.number,
            validator: (value) {
              final port = int.tryParse(value?.trim() ?? '');
              return port == null || port < 1 || port > 65535
                  ? l.setupInvalidPort
                  : null;
            },
            enabled: !_loading,
          ),
          const SizedBox(height: 12),
          TextFormField(
            key: const Key('setup_default_model'),
            controller: _defaultModel,
            decoration: InputDecoration(labelText: l.setupDefaultModel),
            validator: (value) =>
                value == null || value.trim().isEmpty ? l.required : null,
            enabled: !_loading,
          ),
          const SizedBox(height: 8),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text(l.setupAdvanced),
            children: [
              TextFormField(
                key: const Key('setup_max_body_bytes'),
                controller: _maxBodyBytes,
                decoration: InputDecoration(labelText: l.setupMaxBodyBytes),
                keyboardType: TextInputType.number,
                validator: (value) {
                  final size = int.tryParse(value?.trim() ?? '');
                  return size == null || size < 1048576 || size > 1073741824
                      ? l.setupInvalidMaxBodyBytes
                      : null;
                },
                enabled: !_loading,
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('setup_browser_binary'),
                controller: _browserBinaryPath,
                decoration: InputDecoration(
                  labelText: l.setupBrowserBinaryPath,
                ),
                enabled: !_loading,
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('setup_allowed_origin'),
                controller: _allowedOrigin,
                decoration: InputDecoration(labelText: l.setupAllowedOrigin),
                enabled: !_loading,
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('setup_push_contact'),
                controller: _pushContact,
                decoration: InputDecoration(labelText: l.setupPushContact),
                enabled: !_loading,
              ),
              SwitchListTile(
                key: const Key('setup_secure_cookie'),
                contentPadding: EdgeInsets.zero,
                title: Text(l.setupSecureCookie),
                value: _secureCookie,
                onChanged: _loading
                    ? null
                    : (value) => setState(() => _secureCookie = value),
              ),
              SwitchListTile(
                key: const Key('setup_trust_proxy'),
                contentPadding: EdgeInsets.zero,
                title: Text(l.setupTrustProxy),
                value: _trustProxy,
                onChanged: _loading
                    ? null
                    : (value) => setState(() => _trustProxy = value),
              ),
            ],
          ),
          if (_error.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(_error, style: TextStyle(color: theme.colorScheme.error)),
            if (_configLoadFailed)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  key: const Key('setup_retry_config'),
                  onPressed: _loading ? null : () => unawaited(_loadConfig()),
                  child: Text(l.retry),
                ),
              ),
          ],
          const SizedBox(height: 20),
          FilledButton(
            key: const Key('setup_finish'),
            onPressed: _loading ? null : () => unawaited(_finish()),
            child: _buttonChild(l.setupFinish),
          ),
        ],
      ),
    );
  }

  Widget _buildRestart(ThemeData theme, AppLocalizations l) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l.setupTitle, style: theme.textTheme.headlineSmall),
        const SizedBox(height: 16),
        Text(l.setupRestartRequired),
        const SizedBox(height: 20),
        FilledButton(
          key: const Key('setup_done'),
          onPressed: context.read<AppState>().closeDialog,
          child: Text(l.close),
        ),
      ],
    );
  }

  Widget _buttonChild(String label) {
    return _loading
        ? const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : Text(label);
  }
}

class _Notice extends StatelessWidget {
  final String text;

  const _Notice({required this.text});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(text),
    );
  }
}
