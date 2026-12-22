import 'package:devinorium_frontend/api/api_service.dart';
import 'package:devinorium_frontend/client/client_core_worker.dart';
import 'package:devinorium_frontend/services/local_server_io.dart';
import 'package:devinorium_frontend/state/thread_store.dart';

void main() {
  final types = <Object?>[
    ApiService,
    LocalServerManager,
    ThreadStore,
    runClientCoreWorker,
  ];
  if (types.isEmpty) throw StateError('unreachable');
}
