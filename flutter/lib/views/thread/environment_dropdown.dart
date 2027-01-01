part of '../thread_page.dart';

class _IsolationDropdown extends StatelessWidget {
  final String value;
  final ValueChanged<String> onChanged;
  final bool enabled;
  final bool compact;

  const _IsolationDropdown({
    required this.value,
    required this.onChanged,
    this.enabled = true,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final modes = isolationModeLabels(l10n(context));
    final selected = value == 'isolated' ? 'isolated' : 'host';
    return DropdownButton<String>(
      key: const Key('thread_isolation'),
      value: selected,
      underline: const SizedBox(),
      isDense: true,
      iconSize: 16,
      padding: compact ? const EdgeInsets.symmetric(horizontal: 4) : null,
      style: Theme.of(context).textTheme.bodyMedium,
      selectedItemBuilder: compact
          ? (_) => [
              for (final (_, label) in modes)
                Text(
                  label.split(RegExp(r'[\s-]')).first,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                ),
            ]
          : null,
      items: [
        for (final (id, label) in modes)
          DropdownMenuItem<String>(value: id, child: Text(label)),
      ],
      onChanged: enabled
          ? (next) {
              if (next != null) onChanged(next);
            }
          : null,
    );
  }
}

class _IsolatedWorkspaceDisplay extends StatefulWidget {
  final String threadId;

  const _IsolatedWorkspaceDisplay({required this.threadId});

  @override
  State<_IsolatedWorkspaceDisplay> createState() =>
      _IsolatedWorkspaceDisplayState();
}

class _IsolatedWorkspaceDisplayState extends State<_IsolatedWorkspaceDisplay> {
  Timer? _timer;
  Uint8List? _png;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 700), (_) {
      unawaited(_tick());
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_tick());
    });
  }

  @override
  void didUpdateWidget(covariant _IsolatedWorkspaceDisplay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.threadId != widget.threadId) {
      _png = null;
      unawaited(_tick());
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _tick() async {
    if (_busy) return;
    final id = widget.threadId;
    if (!mounted || id.isEmpty) return;
    _busy = true;
    try {
      final api = context.read<AppState>().api;
      final workspace = await api.getThreadWorkspace(id);
      if (!mounted || widget.threadId != id) return;
      if (workspace == null || !workspace.display) {
        _clear();
        return;
      }
      final png = await api.getThreadWorkspaceDisplay(id);
      if (!mounted || widget.threadId != id) return;
      if (png == null || png.isEmpty) {
        _clear();
        return;
      }
      if (listEquals(_png, png)) return;
      setState(() => _png = png);
    } catch (_) {
      if (!mounted || widget.threadId != id) return;
    } finally {
      _busy = false;
    }
  }

  void _clear() {
    if (_png == null) return;
    setState(() => _png = null);
  }

  @override
  Widget build(BuildContext context) {
    final png = _png;
    if (png == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(8),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: IgnorePointer(
            child: Image.memory(
              png,
              key: const Key('isolated_workspace_display'),
              height: 160,
              width: double.infinity,
              fit: BoxFit.contain,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    );
  }
}
