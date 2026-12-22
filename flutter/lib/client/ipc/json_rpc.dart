import 'dart:convert';

const jsonRpcVersion = '2.0';
const clientCoreProtocolVersion = 1;

const parseError = -32700;
const invalidRequest = -32600;
const methodNotFound = -32601;
const invalidParams = -32602;
const internalError = -32603;

class JsonRpcFailure implements Exception {
  final int code;
  final String message;
  final Object? data;

  JsonRpcFailure(this.code, this.message, {this.data});

  Map<String, dynamic> toJson() => {
    'code': code,
    'message': message,
    if (data != null) 'data': data,
  };

  @override
  String toString() => message;
}

String encodeJsonRpcLine(Map<String, dynamic> value) => jsonEncode(value);

Map<String, dynamic> jsonRpcResult(Object? id, Object? result) => {
  'jsonrpc': jsonRpcVersion,
  'id': id,
  'result': result,
};

Map<String, dynamic> jsonRpcError(Object? id, int code, String message) => {
  'jsonrpc': jsonRpcVersion,
  'id': id,
  'error': {'code': code, 'message': message},
};

Map<String, dynamic> jsonRpcNotification(
  String method,
  Map<String, dynamic> params,
) => {'jsonrpc': jsonRpcVersion, 'method': method, 'params': params};
