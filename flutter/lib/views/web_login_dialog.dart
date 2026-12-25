import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n.dart';
import '../state/app_state.dart';

/// Web sign-in prompt. Same fields as the add-server dialog minus the server
/// URL, since the web build always talks to the same origin.
class WebLoginDialog extends StatefulWidget {
  const WebLoginDialog({super.key});

  @override
  State<WebLoginDialog> createState() => _WebLoginDialogState();
}

class _WebLoginDialogState extends State<WebLoginDialog> {
  final _formKey = GlobalKey<FormState>();
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _totp = TextEditingController();
  final _recoveryCode = TextEditingController();
  final _totpFocus = FocusNode();
  final _recoveryFocus = FocusNode();
  bool _showTotp = false;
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
        totp: _totp.text.trim().isEmpty ? null : _totp.text.trim(),
        recoveryCode: _recoveryMode ? _recoveryCode.text.trim() : null,
      );
      if (!mounted) return;
      if (error != null) {
        final l = l10n(context);
        setState(() {
          _error = error;
          _showTotp = _showTotp || error == l.totpPrompt;
        });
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = l10n(context);
    final recoveryAvailable = context.select<AppState, bool>(
      (state) => state.setupStatus?.ownerRecoveryAvailable ?? false,
    );

    String? validateRequired(String? value) {
      return value == null || value.trim().isEmpty ? l.required : null;
    }

    String? validatePassword(String? value) {
      if (value == null || value.isEmpty) return l.required;
      if (_recoveryMode && value.length < 12) return l.atLeast12Characters;
      return null;
    }

    final hasSecondStep = _showTotp || _recoveryMode;

    return Stack(
      children: [
        ModalBarrier(
          color: theme.colorScheme.scrim.withValues(alpha: 0.4),
          dismissible: false,
        ),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Card(
              margin: const EdgeInsets.all(24),
              elevation: 3,
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Form(
                  key: _formKey,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          _recoveryMode
                              ? l.recoverOwnerAccess
                              : l.signInToYourAccount,
                          style: theme.textTheme.headlineSmall,
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _username,
                          decoration: InputDecoration(
                            labelText: l.username,
                          ),
                          validator: validateRequired,
                          enabled: !_loading,
                          textInputAction: TextInputAction.next,
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _password,
                          decoration: InputDecoration(
                            labelText: l.password,
                          ),
                          obscureText: true,
                          validator: validatePassword,
                          enabled: !_loading,
                          textInputAction: hasSecondStep
                              ? TextInputAction.next
                              : TextInputAction.done,
                          onFieldSubmitted: (_) {
                            if (_recoveryMode) {
                              _recoveryFocus.requestFocus();
                            } else if (_showTotp) {
                              _totpFocus.requestFocus();
                            } else {
                              unawaited(_submit());
                            }
                          },
                        ),
                        const SizedBox(height: 12),
                        if (_recoveryMode)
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
                          )
                        else
                          TextFormField(
                            controller: _totp,
                            focusNode: _totpFocus,
                            decoration: InputDecoration(
                              labelText: l.totpCode,
                              hintText: l.totpHint,
                              helperText:
                                  _showTotp ? null : l.totpOptional,
                            ),
                            validator: _showTotp ? validateRequired : null,
                            keyboardType: TextInputType.number,
                            enabled: !_loading,
                            textInputAction: TextInputAction.done,
                            onFieldSubmitted: (_) => unawaited(_submit()),
                          ),
                        if (recoveryAvailable || _recoveryMode) ...[
                          const SizedBox(height: 4),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton(
                              onPressed: _loading
                                  ? null
                                  : () => setState(() {
                                        _recoveryMode = !_recoveryMode;
                                        _error = '';
                                      }),
                              child: Text(
                                _recoveryMode
                                    ? l.backToSignIn
                                    : l.recoverOwnerAccess,
                              ),
                            ),
                          ),
                        ],
                        if (_error.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Text(
                            _error,
                            style: TextStyle(
                              color: theme.colorScheme.error,
                            ),
                          ),
                        ],
                        const SizedBox(height: 20),
                        FilledButton(
                          onPressed: _loading ? null : () => unawaited(_submit()),
                          child: _loading
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : Text(
                                  _recoveryMode
                                      ? l.resetPasswordAndSignIn
                                      : l.signIn,
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
