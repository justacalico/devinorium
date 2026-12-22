import 'package:nocterm/nocterm.dart';

import '../app/tui_data.dart';

class TuiSidebar extends StatelessComponent {
  const TuiSidebar({
    super.key,
    required this.project,
    required this.threads,
    required this.activeThreadId,
    required this.runningThreadIds,
    required this.focused,
    required this.selectedIndex,
  });

  final Map<String, dynamic> project;
  final List<Map<String, dynamic>> threads;
  final String? activeThreadId;
  final Set<String> runningThreadIds;
  final bool focused;
  final int selectedIndex;

  @override
  Component build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        border: BoxBorder(
          right: BorderSide(color: focused ? Colors.cyan : Colors.gray),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 1),
            child: Text(
              asString(project['name'], 'Project'),
              style: TextStyle(
                color: Colors.brightWhite,
                fontWeight: FontWeight.bold,
              ),
              maxLines: 1,
            ),
          ),
          Text(
            asString(project['path']),
            style: TextStyle(color: Colors.gray),
            maxLines: 1,
          ),
          const SizedBox(height: 1),
          Expanded(
            child: threads.isEmpty
                ? Text('No threads', style: TextStyle(color: Colors.gray))
                : ListView.builder(
                    itemCount: threads.length,
                    itemBuilder: (context, index) {
                      final thread = threads[index];
                      final id = asString(thread['id']);
                      final active = id == activeThreadId;
                      final selected = focused && index == selectedIndex;
                      final running = runningThreadIds.contains(id);
                      final title = asString(thread['title'], 'Untitled');
                      final marker = running
                          ? '*'
                          : thread['unread'] == true
                          ? '+'
                          : ' ';
                      return Container(
                        padding: const EdgeInsets.symmetric(horizontal: 1),
                        decoration: BoxDecoration(
                          color: selected
                              ? Color.fromRGB(30, 70, 100)
                              : active
                              ? Color.fromRGB(20, 40, 60)
                              : null,
                        ),
                        child: Text(
                          '$marker $title',
                          maxLines: 1,
                          style: TextStyle(
                            color: active ? Colors.cyan : Colors.white,
                            fontWeight: active
                                ? FontWeight.bold
                                : FontWeight.normal,
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
