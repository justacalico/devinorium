import 'package:nocterm/nocterm.dart';

import '../app/tui_data.dart';
import 'modal_frame.dart';

class TuiThreadPicker extends StatelessComponent {
  const TuiThreadPicker({
    super.key,
    required this.threads,
    required this.selectedIndex,
    required this.activeThreadId,
  });

  final List<Map<String, dynamic>> threads;
  final int selectedIndex;
  final String? activeThreadId;

  @override
  Component build(BuildContext context) {
    return TuiModalFrame(
      title: 'Open thread',
      height: 20,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: ListView.builder(
              itemCount: threads.length,
              itemBuilder: (context, index) {
                final thread = threads[index];
                final id = asString(thread['id']);
                final selected = index == selectedIndex;
                final active = id == activeThreadId;
                return Text(
                  '${selected ? '>' : ' '} ${active ? '*' : ' '} ${asString(thread['title'], 'Untitled')}  ${asString(thread['updated_at'])}',
                  maxLines: 1,
                  style: TextStyle(
                    color: selected
                        ? Colors.cyan
                        : active
                        ? Colors.green
                        : Colors.white,
                  ),
                );
              },
            ),
          ),
          Text(
            'Up/Down select · Enter open · Esc close',
            style: TextStyle(color: Colors.gray),
          ),
        ],
      ),
    );
  }
}
