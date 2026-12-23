import 'package:nocterm/nocterm.dart';

import 'modal_frame.dart';

class TuiLoginModal extends StatelessComponent {
  const TuiLoginModal({
    super.key,
    required this.serverUrl,
    required this.usernameController,
    required this.passwordController,
    required this.totpController,
    required this.activeField,
    required this.error,
    required this.busy,
    required this.onSubmit,
  });

  final String serverUrl;
  final TextEditingController usernameController;
  final TextEditingController passwordController;
  final TextEditingController totpController;
  final int activeField;
  final String error;
  final bool busy;
  final ValueChanged<String> onSubmit;

  @override
  Component build(BuildContext context) {
    return TuiModalFrame(
      title: 'Log in',
      height: 17,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(serverUrl, style: TextStyle(color: Colors.gray), maxLines: 1),
          const SizedBox(height: 1),
          _fieldLabel('Username', activeField == 0),
          TextField(
            controller: usernameController,
            focused: activeField == 0,
            height: 1,
            placeholder: 'username',
            onSubmitted: (_) => onSubmit('next'),
          ),
          _fieldLabel('Password', activeField == 1),
          TextField(
            controller: passwordController,
            focused: activeField == 1,
            height: 1,
            obscureText: true,
            placeholder: 'password',
            onSubmitted: (_) => onSubmit('next'),
          ),
          _fieldLabel('TOTP (if enabled)', activeField == 2),
          TextField(
            controller: totpController,
            focused: activeField == 2,
            height: 1,
            placeholder: '123456',
            onSubmitted: (_) => onSubmit('submit'),
          ),
          if (error.isNotEmpty)
            Text(error, style: TextStyle(color: Colors.red), maxLines: 2),
          const Spacer(),
          Text(
            busy ? 'Signing in…' : 'Tab/Arrows move · Enter sign in',
            style: TextStyle(color: Colors.gray),
          ),
        ],
      ),
    );
  }

  Component _fieldLabel(String label, bool active) {
    return Text(
      label,
      style: TextStyle(color: active ? Colors.cyan : Colors.gray),
    );
  }
}
