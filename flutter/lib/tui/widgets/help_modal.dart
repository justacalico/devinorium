import 'package:nocterm/nocterm.dart';

import 'modal_frame.dart';

class TuiHelpModal extends StatelessComponent {
  const TuiHelpModal({super.key});

  static const lines = [
    'Commands',
    '/help                         show this help',
    '/project list|ls               list projects',
    '/project open <project>        open by number, name, id, or path',
    '/project add <path>            add and open a project path',
    '/project clone <git-url>       clone and open a repository',
    '/project remove <project>      remove a project',
    '/project leave                 leave the current project',
    '/thread new [title]            create a thread',
    '/thread list|ls                list threads',
    '/thread open <thread>          open by number, id, or title',
    '/thread rename <title>         rename the current thread',
    '/thread close [thread]         close a thread',
    '/thread details                show ids, branch, and merge request',
    '/server list|ls                list saved servers',
    '/server switch <server>        switch server, or local',
    '/provider list|ls              list providers',
    '/provider select <provider>    select a provider',
    '/model list|ls                 list models',
    '/model select <model>          select a model',
    '/model                         open the model picker',
    '',
    'Keys',
    'Shift+Enter                    insert a composer newline',
    'Ctrl+V                         paste text, file paths, or an image',
    'Ctrl+N                         new thread',
    'Ctrl+O                         open thread picker',
    'Ctrl+P                         thread settings',
    'Tab                            move between transcript and composer',
    'Ctrl+C                         clear input, stop run, or quit',
    'Esc                            close dialog or focus composer',
  ];

  @override
  Component build(BuildContext context) {
    return TuiModalFrame(
      title: 'Help',
      width: 82,
      height: 28,
      child: ListView(
        keyboardScrollable: true,
        children: [
          for (final line in lines)
            Text(
              line,
              maxLines: 1,
              style: TextStyle(
                color: line == 'Commands' || line == 'Keys'
                    ? Colors.cyan
                    : Colors.white,
                fontWeight: line == 'Commands' || line == 'Keys'
                    ? FontWeight.bold
                    : FontWeight.normal,
              ),
            ),
          const SizedBox(height: 1),
          Text('Esc closes', style: TextStyle(color: Colors.gray)),
        ],
      ),
    );
  }
}
