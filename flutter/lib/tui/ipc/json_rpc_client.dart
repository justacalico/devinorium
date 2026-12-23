import 'dart:async';
import 'dart:convert';

import '../../client/ipc/json_rpc.dart';

class JsonRpcNotification {
  final String method;
  final Map<String, dynamic> params;

  JsonRpcNotification(this.method, this.params);
}

class _PendingRpc {
  _PendingRpc(this.completer);

  final Completer<Map<String, dynamic>> completer;
  Timer? timeout;
}

class JsonRpcClient {
  JsonRpcClient({
    required Stream<String> lines,
    required this._writeLine,
    this.requestTimeout = const Duration(seconds: 30),
  }) {
    _subscription = lines.listen(
      _handleLine,
      onError: (Object error) => _failAll(error),
      onDone: () => _failAll(StateError('worker closed')),
    );
  }

  final void Function(String) _writeLine;
  final Duration requestTimeout;
  late final StreamSubscription<String> _subscription;
  final _pending = <String, _PendingRpc>{};
  final _notifications = StreamController<JsonRpcNotification>.broadcast();
  var _nextId = 1;
  var _closed = false;

  Stream<JsonRpcNotification> get notifications => _notifications.stream;

  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, dynamic> params = const {},
  ]) {
    if (_closed) return Future.error(StateError('RPC client is closed'));
    final id = _nextId++;
    final completer = Completer<Map<String, dynamic>>();
    final key = jsonEncode(id);
    final pending = _PendingRpc(completer);
    _pending[key] = pending;
    pending.timeout = Timer(requestTimeout, () {
      if (!identical(_pending.remove(key), pending) || completer.isCompleted) {
        return;
      }
      completer.completeError(
        TimeoutException('RPC request timed out', requestTimeout),
      );
    });
    _writeLine(
      jsonEncode({
        'jsonrpc': jsonRpcVersion,
        'id': id,
        'method': method,
        'params': params,
      }),
    );
    return completer.future;
  }

  void _handleLine(String line) {
    Object? decoded;
    try {
      decoded = jsonDecode(line);
    } catch (_) {
      return;
    }
    if (decoded is! Map) return;
    final frame = Map<String, dynamic>.from(decoded);
    if (frame.containsKey('method') && !frame.containsKey('id')) {
      final method = frame['method'];
      final params = frame['params'];
      if (method is String) {
        _notifications.add(
          JsonRpcNotification(
            method,
            params is Map ? Map<String, dynamic>.from(params) : {},
          ),
        );
      }
      return;
    }
    if (!frame.containsKey('id')) return;
    final key = jsonEncode(frame['id']);
    final pending = _pending.remove(key);
    if (pending == null) return;
    pending.timeout?.cancel();
    final completer = pending.completer;
    if (completer.isCompleted) return;
    final error = frame['error'];
    if (error is Map) {
      final data = Map<String, dynamic>.from(error);
      completer.completeError(
        JsonRpcFailure(
          (data['code'] as num?)?.toInt() ?? internalError,
          data['message'] as String? ?? 'RPC request failed',
          data: data['data'],
        ),
      );
      return;
    }
    final result = frame['result'];
    completer.complete(
      result is Map ? Map<String, dynamic>.from(result) : <String, dynamic>{},
    );
  }

  void _failAll(Object error) {
    if (_closed) return;
    _closed = true;
    for (final pending in _pending.values) {
      pending.timeout?.cancel();
      if (!pending.completer.isCompleted) {
        pending.completer.completeError(error);
      }
    }
    _pending.clear();
    if (!_notifications.isClosed) _notifications.addError(error);
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _subscription.cancel();
    for (final pending in _pending.values) {
      pending.timeout?.cancel();
      if (!pending.completer.isCompleted) {
        pending.completer.completeError(StateError('RPC client is closed'));
      }
    }
    _pending.clear();
    await _notifications.close();
  }
}
