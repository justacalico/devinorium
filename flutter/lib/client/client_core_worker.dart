import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'client_core_session.dart';
import 'ipc/frame_codec.dart';
import 'ipc/json_rpc.dart';

class ClientCoreWorker {
  ClientCoreWorker({ClientCoreSession? session, required this.writeLine})
    : session = session ?? ClientCoreSession() {
    this.session.notify = _sendNotification;
  }

  final ClientCoreSession session;
  final void Function(String line) writeLine;
  final _shutdown = Completer<void>();
  var _initialized = false;
  var _shutdownComplete = false;

  Future<void> get done => _shutdown.future;

  void _sendNotification(String method, Map<String, dynamic> params) {
    writeLine(encodeJsonRpcLine(jsonRpcNotification(method, params)));
  }

  Future<void> handleLine(String line) async {
    Object? decoded;
    try {
      decoded = jsonDecode(line);
    } catch (_) {
      writeLine(
        encodeJsonRpcLine(jsonRpcError(null, parseError, 'malformed JSON')),
      );
      return;
    }
    if (decoded is! Map) {
      writeLine(
        encodeJsonRpcLine(jsonRpcError(null, invalidRequest, 'invalid frame')),
      );
      return;
    }
    final frame = Map<String, dynamic>.from(decoded);
    final hasId = frame.containsKey('id');
    final id = frame['id'];
    if (frame['jsonrpc'] != jsonRpcVersion || frame['method'] is! String) {
      if (hasId) {
        writeLine(
          encodeJsonRpcLine(jsonRpcError(id, invalidRequest, 'invalid frame')),
        );
      }
      return;
    }
    final method = frame['method'] as String;
    final rawParams = frame['params'];
    final params = rawParams is Map
        ? Map<String, dynamic>.from(rawParams)
        : <String, dynamic>{};
    if (!hasId) return;

    try {
      final result = await _dispatch(method, params);
      writeLine(encodeJsonRpcLine(jsonRpcResult(id, result)));
      if (method == 'shutdown' && !_shutdownComplete) {
        _shutdownComplete = true;
        _shutdown.complete();
      }
    } on JsonRpcFailure catch (error) {
      writeLine(encodeJsonRpcLine(jsonRpcError(id, error.code, error.message)));
    } on ArgumentError catch (error) {
      writeLine(
        encodeJsonRpcLine(
          jsonRpcError(
            id,
            invalidParams,
            error.message?.toString() ?? '$error',
          ),
        ),
      );
    } catch (error) {
      writeLine(encodeJsonRpcLine(jsonRpcError(id, internalError, '$error')));
    }
  }

  Future<Object?> _dispatch(String method, Map<String, dynamic> params) async {
    if (method != 'initialize' && method != 'shutdown' && !_initialized) {
      throw JsonRpcFailure(invalidRequest, 'worker is not initialized');
    }
    switch (method) {
      case 'initialize':
        if (_initialized) {
          throw JsonRpcFailure(invalidRequest, 'worker is already initialized');
        }
        final rawVersion =
            params['protocol_version'] ?? params['protocolVersion'];
        if (rawVersion is! num ||
            rawVersion.toInt() != clientCoreProtocolVersion) {
          throw JsonRpcFailure(
            invalidParams,
            'unsupported client-core protocol version',
          );
        }
        final result = await session.initialize(params);
        _initialized = true;
        return result;
      case 'shutdown':
        await session.dispose();
        return {'ok': true};
      case 'server/startLocal':
        return session.startLocal();
      case 'server/login':
        return session.login(params);
      case 'server/status':
        return session.serverStatus();
      case 'server/list':
        return {'servers': await session.listServerProfiles()};
      case 'server/switch':
        final target = params['target'];
        if (target is! String || target.trim().isEmpty) {
          throw ArgumentError('target is required');
        }
        return session.switchServer(target);
      case 'projects/list':
        return {'projects': await session.listProjects()};
      case 'projects/createForPath':
        final path = params['path'];
        if (path is! String || path.isEmpty) {
          throw ArgumentError('path is required');
        }
        return {'project': await session.createProjectForPath(path)};
      case 'projects/add':
        final path = params['path'];
        if (path is! String || path.trim().isEmpty) {
          throw ArgumentError('path is required');
        }
        return {'project': await session.addProjectForPath(path)};
      case 'projects/delete':
        final projectId = (params['project_id'] as num?)?.toInt();
        if (projectId == null) throw ArgumentError('project_id is required');
        await session.deleteProject(projectId);
        return {'ok': true};
      case 'projects/clone':
        final url = params['url'];
        if (url is! String || url.trim().isEmpty) {
          throw ArgumentError('url is required');
        }
        return session.cloneProject(url);
      case 'threads/list':
        final projectId = (params['project_id'] as num?)?.toInt();
        if (projectId == null) throw ArgumentError('project_id is required');
        return {'threads': await session.listThreads(projectId)};
      case 'threads/create':
        return {'thread': await session.createThread(params)};
      case 'threads/open':
        return session.openThread(_threadId(params));
      case 'threads/close':
        await session.closeThread(_threadId(params));
        return {'ok': true};
      case 'threads/rename':
        final title = params['title'];
        if (title is! String || title.trim().isEmpty) {
          throw ArgumentError('title is required');
        }
        await session.renameThread(_threadId(params), title);
        return {'ok': true};
      case 'threads/send':
        _threadId(params);
        return session.sendThread(params);
      case 'threads/stop':
        await session.stopThread(_threadId(params));
        return {'ok': true};
      case 'threads/respondPermission':
        await session.respondPermission(
          _threadId(params),
          params['option_id'] as String?,
        );
        return {'ok': true};
      case 'threads/respondAsk':
        final answers = params['answers'];
        await session.respondAsk(
          _threadId(params),
          answers is Map ? Map<String, dynamic>.from(answers) : null,
        );
        return {'ok': true};
      case 'threads/updateSettings':
        _threadId(params);
        return session.updateThreadSettings(params);
      case 'threads/loadMoreMessages':
        return session.loadMoreMessages(_threadId(params));
      case 'thread/getMessages':
        return session.getMessages(params);
      case 'providers/list':
        return {'providers': await session.listProviders()};
      case 'models/list':
        return {
          'models': await session.listModels(params['provider'] as String?),
        };
      default:
        throw JsonRpcFailure(methodNotFound, 'unknown method: $method');
    }
  }

  String _threadId(Map<String, dynamic> params) {
    final threadId = params['thread_id'];
    if (threadId is! String || threadId.isEmpty) {
      throw ArgumentError('thread_id is required');
    }
    return threadId;
  }

  Future<void> close() async {
    await session.dispose();
    if (!_shutdownComplete) {
      _shutdownComplete = true;
      _shutdown.complete();
    }
  }
}

Future<void> runClientCoreWorker() async {
  final splitter = NdjsonFrameSplitter();
  late final ClientCoreWorker worker;
  worker = ClientCoreWorker(
    writeLine: stdout.writeln,
    session: ClientCoreSession(),
  );

  final inputDone = Completer<void>();
  var requestQueue = Future<void>.value();
  final subscription = stdin.listen(
    (chunk) {
      List<Uint8List> frames;
      try {
        frames = splitter.push(chunk);
      } on FrameTooLargeException catch (error) {
        stdout.writeln(
          encodeJsonRpcLine(
            jsonRpcError(null, invalidRequest, error.toString()),
          ),
        );
        return;
      }
      for (final frame in frames) {
        try {
          final line = utf8.decode(frame, allowMalformed: false);
          requestQueue = requestQueue.then((_) async {
            try {
              await worker.handleLine(line);
            } catch (error) {
              stderr.writeln('client-core request error: $error');
            }
          });
        } catch (_) {
          stdout.writeln(
            encodeJsonRpcLine(jsonRpcError(null, parseError, 'malformed JSON')),
          );
        }
      }
    },
    onError: (Object error) {
      stderr.writeln('client-core stdin error: $error');
      inputDone.complete();
    },
    onDone: inputDone.complete,
  );

  await Future.any([worker.done, inputDone.future]);
  await subscription.cancel();
  try {
    await requestQueue.timeout(const Duration(seconds: 3));
  } on TimeoutException {
    stderr.writeln('client-core shutdown timed out waiting for requests');
  }
  if (!worker._shutdownComplete) {
    try {
      await worker.close().timeout(const Duration(seconds: 8));
    } catch (error) {
      stderr.writeln('client-core shutdown error: $error');
    }
  }
  await stdout.flush();
  exit(0);
}
