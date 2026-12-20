part of '../sidebar.dart';

/// Horizontal drill animation between the project list and a project's threads.
///
/// The project pane sits underneath and eases left + fades as the thread pane
/// slides in from the right. Going back reverses that so the thread list
/// slides off and the project list is revealed.
class _SidebarDrillSlide extends StatefulWidget {
  final bool inProject;
  final Widget projects;
  final Widget threads;

  const _SidebarDrillSlide({
    required this.inProject,
    required this.projects,
    required this.threads,
  });

  static const duration = Duration(milliseconds: 280);

  @override
  State<_SidebarDrillSlide> createState() => _SidebarDrillSlideState();
}

class _SidebarDrillSlideState extends State<_SidebarDrillSlide>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: _SidebarDrillSlide.duration,
      value: widget.inProject ? 1.0 : 0.0,
    );
  }

  @override
  void didUpdateWidget(_SidebarDrillSlide oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.inProject == oldWidget.inProject) return;
    if (widget.inProject) {
      _controller.forward();
    } else {
      _controller.reverse();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final t = Curves.easeInOutCubic.transform(_controller.value);
          final animating = _controller.isAnimating;
          return Stack(
            fit: StackFit.expand,
            children: [
              Offstage(
                offstage: !animating && widget.inProject,
                child: IgnorePointer(
                  ignoring: widget.inProject,
                  child: Opacity(
                    opacity: 1 - t,
                    child: FractionalTranslation(
                      translation: Offset(-0.3 * t, 0),
                      child: widget.projects,
                    ),
                  ),
                ),
              ),
              Offstage(
                offstage: !animating && !widget.inProject,
                child: IgnorePointer(
                  ignoring: !widget.inProject,
                  child: FractionalTranslation(
                    translation: Offset(1 - t, 0),
                    child: widget.threads,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
