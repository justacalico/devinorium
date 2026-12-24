import 'package:nocterm/nocterm.dart';

import '../app/tui_data.dart';

class TuiTranscriptView extends StatelessComponent {
  const TuiTranscriptView({
    super.key,
    required this.messages,
    required this.streaming,
    required this.controller,
    required this.focused,
    this.notices = const [],
  });

  final List<Map<String, dynamic>> messages;
  final List<String> notices;
  final Map<String, dynamic> streaming;
  final AutoScrollController controller;
  final bool focused;

  @override
  Component build(BuildContext context) {
    final items = <Component>[
      for (final message in messages) TuiMessageTile(message: message),
      for (final notice in notices) TuiNoticeTile(notice: notice),
    ];
    final liveParts = asMapList(streaming['parts']);
    if (liveParts.isNotEmpty) {
      items.add(TuiPartsTile(parts: liveParts, title: 'Agent', live: true));
    }
    final plan = asMap(streaming['plan']);
    final steps = asMapList(plan['steps']);
    if (steps.isNotEmpty) {
      items.add(TuiPlanTile(plan: plan));
    }
    final rateLimit = asMap(streaming['rate_limit']);
    if (rateLimit.isNotEmpty) {
      items.add(
        Padding(
          padding: const EdgeInsets.all(1),
          child: Text(
            'Rate limit: retry ${asInt(rateLimit['attempt'])}/${asInt(rateLimit['max_attempts'])} at ${asString(rateLimit['retry_at'])}',
            style: TextStyle(color: Colors.yellow),
          ),
        ),
      );
    }
    final error = asString(streaming['error']);
    if (error.isNotEmpty) {
      items.add(
        Padding(
          padding: const EdgeInsets.all(1),
          child: Text(error, style: TextStyle(color: Colors.red)),
        ),
      );
    }

    return Container(
      decoration: focused
          ? BoxDecoration(
              border: BoxBorder(left: BorderSide(color: Colors.cyan)),
            )
          : null,
      child: items.isEmpty
          ? Center(
              child: Text(
                'No messages yet. Type a prompt below.',
                style: TextStyle(color: Colors.gray),
              ),
            )
          : Scrollbar(
              controller: controller,
              thumbVisibility: true,
              child: ListView(
                controller: controller,
                padding: const EdgeInsets.all(1),
                children: items,
              ),
            ),
    );
  }
}

class TuiNoticeTile extends StatelessComponent {
  const TuiNoticeTile({super.key, required this.notice});

  final String notice;

  @override
  Component build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 1),
      padding: const EdgeInsets.symmetric(horizontal: 1),
      decoration: BoxDecoration(
        border: BoxBorder(left: BorderSide(color: Colors.yellow)),
      ),
      child: Text(notice, style: TextStyle(color: Colors.yellow)),
    );
  }
}

class TuiMessageTile extends StatelessComponent {
  const TuiMessageTile({super.key, required this.message});

  final Map<String, dynamic> message;

  @override
  Component build(BuildContext context) {
    final role = asString(message['role'], 'assistant');
    final isUser = role == 'user';
    final parts = asMapList(message['parts']);
    final hasTextPart = parts.any((part) => part['type'] == 'text');
    final hasThinkingPart = parts.any((part) => part['type'] == 'thinking');
    final merged = <Map<String, dynamic>>[
      if (!hasTextPart && asString(message['content']).isNotEmpty)
        {'type': 'text', 'content': asString(message['content'])},
      if (!hasThinkingPart && asString(message['thinking']).isNotEmpty)
        {'type': 'thinking', 'content': asString(message['thinking'])},
      ...parts,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          isUser ? 'You' : 'Agent',
          style: TextStyle(
            color: isUser ? Colors.green : Colors.cyan,
            fontWeight: FontWeight.bold,
          ),
        ),
        if (merged.isEmpty)
          Text(' ', style: TextStyle(color: Colors.gray))
        else
          for (final part in merged) TuiMessagePart(part: part),
        const SizedBox(height: 1),
      ],
    );
  }
}

class TuiPartsTile extends StatelessComponent {
  const TuiPartsTile({
    super.key,
    required this.parts,
    required this.title,
    this.live = false,
  });

  final List<Map<String, dynamic>> parts;
  final String title;
  final bool live;

  @override
  Component build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          live ? '$title (live)' : title,
          style: TextStyle(color: Colors.cyan, fontWeight: FontWeight.bold),
        ),
        for (final part in parts) TuiMessagePart(part: part),
        const SizedBox(height: 1),
      ],
    );
  }
}

class TuiMessagePart extends StatelessComponent {
  const TuiMessagePart({super.key, required this.part});

  final Map<String, dynamic> part;

  @override
  Component build(BuildContext context) {
    switch (asString(part['type'], 'text')) {
      case 'thinking':
        return Padding(
          padding: const EdgeInsets.only(left: 2),
          child: Text(
            asString(part['content']),
            style: TextStyle(color: Colors.gray, fontStyle: FontStyle.italic),
          ),
        );
      case 'tool_call':
        return TuiToolCallTile(part: part);
      default:
        return MarkdownText(asString(part['content']));
    }
  }
}

class TuiToolCallTile extends StatelessComponent {
  const TuiToolCallTile({super.key, required this.part});

  final Map<String, dynamic> part;

  @override
  Component build(BuildContext context) {
    final status = asString(part['status']);
    final title = asString(part['title'], asString(part['kind'], 'tool'));
    final command = asString(part['command']);
    final output = asString(part['output'], asString(part['output_preview']));
    final color = switch (status) {
      'completed' || 'success' => Colors.green,
      'failed' || 'error' => Colors.red,
      'running' || 'in_progress' => Colors.yellow,
      _ => Colors.gray,
    };
    return Container(
      margin: const EdgeInsets.only(left: 2),
      padding: const EdgeInsets.symmetric(horizontal: 1),
      decoration: BoxDecoration(
        border: BoxBorder(left: BorderSide(color: color)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$status  $title', style: TextStyle(color: color)),
          if (command.isNotEmpty)
            Text(command, style: TextStyle(color: Colors.gray), maxLines: 3),
          if (output.isNotEmpty)
            Text(
              _tail(output),
              style: TextStyle(color: Colors.white),
              maxLines: 14,
            ),
        ],
      ),
    );
  }

  static String _tail(String value) {
    final lines = value.split('\n');
    if (lines.length <= 14) return value;
    return '...\n${lines.sublist(lines.length - 14).join('\n')}';
  }
}

class TuiPlanTile extends StatelessComponent {
  const TuiPlanTile({super.key, required this.plan});

  final Map<String, dynamic> plan;

  @override
  Component build(BuildContext context) {
    final steps = asMapList(plan['steps']);
    return Container(
      margin: const EdgeInsets.only(bottom: 1),
      padding: const EdgeInsets.all(1),
      decoration: BoxDecoration(border: BoxBorder.all(color: Colors.yellow)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Plan', style: TextStyle(color: Colors.yellow)),
          for (final step in steps)
            Text(
              '${_marker(asString(step['status']))} ${asString(step['step'])}',
              style: TextStyle(
                color: asString(step['status']) == 'completed'
                    ? Colors.green
                    : asString(step['status']) == 'in_progress'
                    ? Colors.yellow
                    : Colors.gray,
              ),
            ),
        ],
      ),
    );
  }

  static String _marker(String status) => switch (status) {
    'completed' => '[x]',
    'in_progress' => '[>]',
    _ => '[ ]',
  };
}
