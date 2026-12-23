import 'package:nocterm/nocterm.dart';

import 'modal_frame.dart';

class TuiHelpModal extends StatelessComponent {
  const TuiHelpModal({super.key});

  @override
  Component build(BuildContext context) {
    return TuiModalFrame(
      title: 'Keyboard help',
      height: 19,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: const [
          Text('Tab              move between sidebar, transcript, composer'),
          Text('Enter            send from composer / choose in dialogs'),
          Text('Ctrl+J           insert a composer newline'),
          Text('Ctrl+N           new thread'),
          Text('Ctrl+O           open thread picker'),
          Text('Ctrl+P           provider, model, and permission picker'),
          Text('Ctrl+C           clear composer, stop run, or quit'),
          Text('q                quit outside text input'),
          Text('Esc              close dialog or focus composer'),
          Text('?                show this help outside text input'),
          Spacer(),
          Text('Esc closes', style: TextStyle(color: Colors.gray)),
        ],
      ),
    );
  }
}
