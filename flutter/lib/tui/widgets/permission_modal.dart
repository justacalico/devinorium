import 'package:nocterm/nocterm.dart';

import '../app/tui_data.dart';
import 'modal_frame.dart';

class TuiPermissionModal extends StatelessComponent {
  const TuiPermissionModal({
    super.key,
    required this.permission,
    required this.selectedIndex,
  });

  final Map<String, dynamic> permission;
  final int selectedIndex;

  @override
  Component build(BuildContext context) {
    final options = asMapList(permission['options']);
    return TuiModalFrame(
      title: 'Permission required',
      height: 16,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(asString(permission['title'], 'Allow this action?')),
          if (asString(permission['input']).isNotEmpty)
            Text(
              asString(permission['input']),
              style: TextStyle(color: Colors.gray),
              maxLines: 3,
            ),
          const SizedBox(height: 1),
          for (var i = 0; i < options.length; i++)
            Text(
              '${i == selectedIndex ? '>' : ' '} ${asString(options[i]['label'], asString(options[i]['id']))}',
              style: TextStyle(
                color: i == selectedIndex ? Colors.cyan : Colors.white,
              ),
            ),
          const Spacer(),
          Text(
            'Up/Down select · Enter answer · Esc reject',
            style: TextStyle(color: Colors.gray),
          ),
        ],
      ),
    );
  }
}
