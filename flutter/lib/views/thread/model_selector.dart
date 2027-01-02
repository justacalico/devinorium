part of '../thread_page.dart';

typedef _ModelSelectorData = ({
  List<ProviderInfo> providers,
  List<ModelInfo> models,
  String selectedProvider,
  String selectedModel,
});

class _ModelSelector extends StatefulWidget {
  final bool enabled;
  final bool providerLocked;
  final bool compact;

  const _ModelSelector({
    this.enabled = true,
    this.providerLocked = false,
    this.compact = false,
  });

  @override
  State<_ModelSelector> createState() => _ModelSelectorState();
}

class _ModelSelectorState extends State<_ModelSelector> {
  final GlobalKey _triggerKey = GlobalKey();
  OverlayEntry? _overlayEntry;

  @override
  void dispose() {
    _removeOverlay();
    super.dispose();
  }

  ModelInfo? _findModel(List<ModelInfo> models, String id) {
    for (final m in models) {
      if (m.id == id) return m;
    }
    return null;
  }

  void _removeOverlay() {
    final entry = _overlayEntry;
    if (entry == null) return;
    _overlayEntry = null;
    entry.remove();
  }

  void _closePicker() {
    if (_overlayEntry == null) return;
    _removeOverlay();
    if (mounted) setState(() {});
  }

  void _togglePicker() {
    if (_overlayEntry != null) {
      _closePicker();
      return;
    }
    final triggerContext = _triggerKey.currentContext;
    final renderBox = triggerContext?.findRenderObject() as RenderBox?;
    if (triggerContext == null || renderBox == null || !renderBox.hasSize) {
      return;
    }

    final state = context.read<AppState>();
    final store = context.read<ThreadStore?>();
    final overlayBox = Overlay.of(context).context.findRenderObject() as RenderBox?;
    final anchor = overlayBox != null
        ? renderBox.localToGlobal(Offset.zero, ancestor: overlayBox) &
              renderBox.size
        : renderBox.localToGlobal(Offset.zero) & renderBox.size;
    _overlayEntry = OverlayEntry(
      builder: (_) => MultiProvider(
        providers: [
          ChangeNotifierProvider<AppState>.value(value: state),
          if (store != null) Provider<ThreadStore>.value(value: store),
        ],
        child: _ModelSelectorPopover(
          anchorRect: anchor,
          providerLocked: widget.providerLocked,
          onClose: _closePicker,
        ),
      ),
    );
    Overlay.of(context).insert(_overlayEntry!);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final appL10n = l10n(context);
    final threadStore = context.read<ThreadStore?>();
    return Selector<AppState, _ModelSelectorData>(
      selector: (_, s) {
        final store = threadStore;
        return (
          providers: s.providers,
          models: s.models,
          selectedProvider: store?.selectedProvider ?? s.selectedProvider,
          selectedModel: store?.selectedModel ?? s.selectedModel,
        );
      },
      builder: (context, data, _) {
        final model = _findModel(data.models, data.selectedModel);
        ProviderInfo? selectedProviderEntry;
        for (final provider in data.providers) {
          if (provider.id == data.selectedProvider) {
            selectedProviderEntry = provider;
            break;
          }
        }
        final missingProvider =
            data.providers.isNotEmpty &&
            data.selectedProvider.isNotEmpty &&
            selectedProviderEntry == null;
        final interactive = widget.enabled && !missingProvider;
        final label = model != null
            ? (widget.compact ? _shortModelLabel(model) : model.label)
            : (data.selectedModel.isNotEmpty
                  ? data.selectedModel
                  : appL10n.noModelSelected);
        final open = _overlayEntry != null;
        return Opacity(
          opacity: interactive ? 1.0 : 0.5,
          child: Tooltip(
            message: missingProvider ? appL10n.providerInstanceMissing : '',
            child: Material(
              color: open
                  ? theme.colorScheme.surfaceContainerHighest
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(6),
              child: InkWell(
                key: const Key('model_selector'),
                borderRadius: BorderRadius.circular(6),
                onTap: interactive ? _togglePicker : null,
                child: Container(
                  key: _triggerKey,
                  constraints: BoxConstraints(
                    maxWidth: widget.compact ? 168 : 224,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (selectedProviderEntry == null)
                        ProviderIcon(
                          providerId: data.selectedProvider,
                          size: 16,
                          color: theme.colorScheme.onSurfaceVariant,
                        )
                      else
                        _ProviderPickerIcon(
                          provider: selectedProviderEntry,
                          providers: data.providers,
                          size: 16,
                          color: theme.colorScheme.onSurfaceVariant,
                          compact: true,
                        ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          label,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurface.withValues(
                              alpha: 0.8,
                            ),
                            fontWeight: FontWeight.w500,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

String _shortModelLabel(ModelInfo m) {
  final family = m.family.trim().toLowerCase();
  final label = m.label.trim();
  if (family.isEmpty) return label;
  if (label.toLowerCase().startsWith(family)) {
    var rest = label.substring(family.length).trim();
    rest = rest.replaceFirst(RegExp(r'^[-_\s]+'), '');
    return rest.isEmpty ? label : rest;
  }
  return label;
}
