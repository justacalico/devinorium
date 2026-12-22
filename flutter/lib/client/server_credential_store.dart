import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../servers/server_profile.dart';

class ServerCredentialStore {
  ServerCredentialStore({String? filePath, Map<String, String>? environment})
    : filePath =
          filePath ?? defaultFilePath(environment ?? Platform.environment);

  final String filePath;

  static String defaultFilePath(
    Map<String, String> environment, {
    String? operatingSystem,
  }) {
    final os = operatingSystem ?? Platform.operatingSystem;
    final ctx = os == 'windows' ? p.windows : p.posix;
    final home = environment['HOME'] ?? environment['USERPROFILE'] ?? '.';
    final String base;
    if (os == 'windows') {
      base =
          environment['APPDATA'] ??
          environment['LOCALAPPDATA'] ??
          ctx.join(home, 'AppData', 'Roaming');
    } else if (os == 'macos') {
      base = ctx.join(home, 'Library', 'Application Support');
    } else {
      final configHome = environment['XDG_CONFIG_HOME'];
      base = configHome != null && configHome.isNotEmpty
          ? configHome
          : ctx.join(home, '.config');
    }
    return ctx.join(base, 'devinorium', 'tui-servers.json');
  }

  Future<List<ServerProfile>> load() async {
    final file = File(filePath);
    if (!await file.exists()) return [];
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! List) return [];
      return [
        for (final entry in decoded)
          if (entry is Map)
            ServerProfile.fromJson(Map<String, dynamic>.from(entry)),
      ];
    } catch (_) {
      return [];
    }
  }

  Future<ServerProfile?> forServer(String baseUrl) async {
    final normalized = normalizeServerUrl(baseUrl);
    final profiles = await load();
    for (final profile in profiles) {
      if (normalizeServerUrl(profile.baseUrl) == normalized) return profile;
    }
    return null;
  }

  Future<void> save(ServerProfile profile) async {
    final profiles = await load();
    final normalized = normalizeServerUrl(profile.baseUrl);
    final next = [
      for (final existing in profiles)
        if (normalizeServerUrl(existing.baseUrl) != normalized) existing,
      profile.copyWith(isPrimary: true),
    ];
    final file = File(filePath);
    await file.parent.create(recursive: true);
    final temp = File('${file.path}.tmp');
    if (await temp.exists()) await temp.delete();
    await temp.create();
    await _makeUserPrivate(temp.path);
    await temp.writeAsString(
      jsonEncode([for (final item in next) item.toJson()]),
      flush: true,
    );
    await temp.rename(file.path);
    await _makeUserPrivate(file.path);
  }

  static Future<void> _makeUserPrivate(String path) async {
    if (Platform.isWindows) return;
    final result = await Process.run('chmod', ['600', path]);
    if (result.exitCode != 0) {
      throw StateError('could not make credential store private');
    }
  }

  static String normalizeServerUrl(String value) {
    var url = value.trim();
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    return url;
  }
}
