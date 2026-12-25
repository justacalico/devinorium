import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n.dart';
import '../state/app_state.dart';

class AuthPanel extends StatefulWidget {
  const AuthPanel({super.key});

  @override
  State<AuthPanel> createState() => _AuthPanelState();
}

class _AuthPanelState extends State<AuthPanel> {
  final _formKey = GlobalKey<FormState>();
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _totp = TextEditingController();
  final _recoveryCode = TextEditingController();
  final _totpFocus = FocusNode();
  final _recoveryFocus = FocusNode();
  bool _totpStep = false;
  bool _recoveryMode = false;
  bool _loading = false;
  String _error = '';

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    _totp.dispose();
    _recoveryCode.dispose();
    _totpFocus.dispose();
    _recoveryFocus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _error = '';
      _loading = true;
    });
    try {
      final state = context.read<AppState>();
      final error = await state.webLogin(
        username: _username.text.trim(),
        password: _password.text,
        totp: _totpStep && !_recoveryMode && _totp.text.trim().isNotEmpty
            ? _totp.text.trim()
            : null,
        recoveryCode: _recoveryMode ? _recoveryCode.text.trim() : null,
      );
      if (!mounted) return;
      if (error != null) {
        final l = l10n(context);
        final needsTotp = !_recoveryMode && error == l.totpPrompt;
        setState(() {
          if (needsTotp) {
            _totpStep = true;
            _error = '';
          } else {
            _error = error;
          }
        });
        if (needsTotp) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _totpFocus.requestFocus();
          });
        }
        return;
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = '$e');
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  void _backToCredentials() {
    setState(() {
      _totpStep = false;
      _error = '';
      _totp.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = l10n(context);
    final recoveryAvailable = context.select<AppState, bool>(
      (state) => state.setupStatus?.ownerRecoveryAvailable ?? false,
    );
    final usernameRequired = context.select<AppState, bool>(
      (state) => state.setupStatus?.usernameRequired ?? true,
    );
    final showUsername = usernameRequired || _recoveryMode;

    String? validateRequired(String? value) {
      return value == null || value.trim().isEmpty ? l.required : null;
    }

    String? validatePassword(String? value) {
      if (value == null || value.isEmpty) return l.required;
      if (_recoveryMode && value.length < 12) return l.atLeast12Characters;
      return null;
    }

    return ColoredBox(
      color: theme.colorScheme.surface,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Icon(
                        _totpStep
                            ? Icons.verified_user_outlined
                            : Icons.lock_outline_rounded,
                        color: theme.colorScheme.onPrimaryContainer,
                        size: 28,
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    _totpStep
                        ? l.twoFactorAuthentication
                        : _recoveryMode
                        ? l.recoverOwnerAccess
                        : l.signInToYourAccount,
                    style: theme.textTheme.headlineSmall,
                    textAlign: TextAlign.center,
                  ),
                  if (_totpStep) ...[
                    const SizedBox(height: 10),
                    Text(
                      l.totpPrompt,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                  const SizedBox(height: 28),
                  if (!_totpStep) ...[
                    if (showUsername) ...[
                      TextFormField(
                        controller: _username,
                        decoration: InputDecoration(labelText: l.username),
                        validator: validateRequired,
                        enabled: !_loading,
                        textInputAction: TextInputAction.next,
                        autofillHints: const [AutofillHints.username],
                      ),
                      const SizedBox(height: 12),
                    ],
                    TextFormField(
                      controller: _password,
                      decoration: InputDecoration(labelText: l.password),
                      obscureText: true,
                      validator: validatePassword,
                      enabled: !_loading,
                      textInputAction: _recoveryMode
                          ? TextInputAction.next
                          : TextInputAction.done,
                      autofillHints: const [AutofillHints.password],
                      onFieldSubmitted: (_) {
                        if (_recoveryMode) {
                          _recoveryFocus.requestFocus();
                        } else {
                          unawaited(_submit());
                        }
                      },
                    ),
                  ] else ...[
                    if (showUsername) ...[
                      Text(
                        _username.text.trim(),
                        style: theme.textTheme.titleMedium,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                    ],
                    TextFormField(
                      key: const ValueKey('auth-totp-field'),
                      controller: _totp,
                      focusNode: _totpFocus,
                      autofocus: true,
                      decoration: InputDecoration(
                        labelText: l.totpCode,
                        hintText: l.totpHint,
                      ),
                      validator: validateRequired,
                      keyboardType: TextInputType.number,
                      enabled: !_loading,
                      textInputAction: TextInputAction.done,
                      autofillHints: const [AutofillHints.oneTimeCode],
                      onFieldSubmitted: (_) => unawaited(_submit()),
                    ),
                  ],
                  if (!_totpStep && _recoveryMode) ...[
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _recoveryCode,
                      focusNode: _recoveryFocus,
                      decoration: InputDecoration(
                        labelText: l.ownerRecoveryCode,
                        helperText: l.ownerRecoveryCodeHelp,
                      ),
                      validator: validateRequired,
                      enabled: !_loading,
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => unawaited(_submit()),
                    ),
                  ],
                  if (!_totpStep && (recoveryAvailable || _recoveryMode)) ...[
                    const SizedBox(height: 4),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: _loading
                            ? null
                            : () => setState(() {
                                _recoveryMode = !_recoveryMode;
                                _totpStep = false;
                                _error = '';
                              }),
                        child: Text(
                          _recoveryMode ? l.backToSignIn : l.recoverOwnerAccess,
                        ),
                      ),
                    ),
                  ],
                  if (_totpStep) ...[
                    const SizedBox(height: 4),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: _loading ? null : _backToCredentials,
                        icon: const Icon(Icons.arrow_back, size: 18),
                        label: Text(l.backToSignIn),
                      ),
                    ),
                  ],
                  if (_error.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      _error,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ],
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: _loading ? null : () => unawaited(_submit()),
                    child: _loading
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(
                            _recoveryMode ? l.resetPasswordAndSignIn : l.signIn,
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
