import 'dart:math' as math;

import 'package:nocterm/nocterm.dart';

class TuiModalFrame extends StatelessComponent {
  const TuiModalFrame({
    super.key,
    required this.title,
    required this.child,
    this.width = 64,
    this.height = 18,
  });

  final String title;
  final Component child;
  final double width;
  final double height;

  @override
  Component build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final frameWidth = constraints.maxWidth.isFinite
            ? math.max(10.0, constraints.maxWidth - 2)
            : width;
        final frameHeight = constraints.maxHeight.isFinite
            ? math.max(6.0, constraints.maxHeight - 2)
            : height;
        return Center(
          child: Container(
            width: math.min(width, frameWidth),
            height: math.min(height, frameHeight),
            decoration: BoxDecoration(
              color: Color.fromRGB(5, 10, 18),
              border: BoxBorder.all(color: Colors.cyan),
            ),
            padding: const EdgeInsets.all(1),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: Colors.cyan,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 1),
                Expanded(child: child),
              ],
            ),
          ),
        );
      },
    );
  }
}
