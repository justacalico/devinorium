import 'package:flutter/foundation.dart';

import 'browser_session.dart';
import 'browser_viewport.dart';

class BrowserPanelStore extends ChangeNotifier {
  bool _open = false;
  bool _disposed = false;

  BrowserSessionClient Function(Uri uri, String? token)? sessionFactory;
  BrowserWebViewFactory? webViewFactory;

  bool get open => _open;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void setOpen(bool value) {
    if (_open == value) return;
    _open = value;
    _notify();
  }

  void toggleOpen() => setOpen(!_open);

  void clear() {
    _open = false;
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
