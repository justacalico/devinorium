import 'package:nocterm/nocterm.dart';

import '../app/tui_data.dart';

class TuiStatusLine extends StatelessComponent {
  const TuiStatusLine({
    super.key,
    required this.server,
    required this.threadState,
    required this.streaming,
    required this.connectionError,
  });

  final Map<String, dynamic> server;
  final Map<String, dynamic> threadState;
  final Map<String, dynamic> streaming;
  final String connectionError;

  @override
  Component build(BuildContext context) {
    final connected = server['connected'] == true;
    final phase = asString(streaming['phase'], 'idle');
    final usage = asMap(asMap(threadState['context_usage'])['usage']);
    final tokens = asInt(usage['total_tokens']);
    final thread = asMap(threadState['thread']);
    final elapsed = elapsedSince(
      asString(threadState['started_at']).isEmpty
          ? asString(streaming['started_at'])
          : asString(threadState['started_at']),
    );
    final parts = [
      asString(
        server['username'],
        asString(
          server['profile_label'],
          asString(server['server_url'], 'local'),
        ),
      ),
      asString(thread['title'], 'No thread'),
      asString(threadState['permission_mode'], 'normal'),
      if (asString(threadState['composer_mode'], 'code') != 'code')
        asString(threadState['composer_mode']),
      if (phase != 'idle') phase,
      if (elapsed.isNotEmpty && phase != 'idle') elapsed,
      if (tokens > 0) '${compactTokens(tokens)} tok',
      if (connectionError.isNotEmpty) connectionError,
    ].where((part) => part.isNotEmpty).join('  ·  ');
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 1),
      decoration: BoxDecoration(
        color: Color.fromRGB(12, 24, 38),
        border: BoxBorder(top: BorderSide(color: Colors.gray)),
      ),
      child: Text(
        parts,
        maxLines: 1,
        style: TextStyle(
          color: connectionError.isNotEmpty
              ? Colors.red
              : connected
              ? Colors.green
              : Colors.yellow,
        ),
      ),
    );
  }
}
