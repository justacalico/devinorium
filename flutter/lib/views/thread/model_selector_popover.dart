part of '../thread_page.dart';

class _ModelSelectorPopoverPlacement {
  final double left;
  final double top;
  final double width;
  final double height;
  final bool openAbove;

  const _ModelSelectorPopoverPlacement({
    required this.left,
    required this.top,
    required this.width,
    required this.height,
    required this.openAbove,
  });
}

_ModelSelectorPopoverPlacement _computeModelSelectorPopoverPlacement({
  required Rect anchorRect,
  required Size viewportSize,
  required double desiredHeight,
  EdgeInsets padding = EdgeInsets.zero,
  EdgeInsets viewInsets = EdgeInsets.zero,
  double popupWidth = 360.0,
  double popupMaxHeight = 346.0,
  double screenMargin = 8.0,
  double anchorGap = 4.0,
}) {
  final minLeft = math.max(padding.left, viewInsets.left) + screenMargin;
  final maxRight =
      viewportSize.width -
      math.max(padding.right, viewInsets.right) -
      screenMargin;
  final minTop = math.max(padding.top, viewInsets.top) + screenMargin;
  final maxBottom =
      viewportSize.height -
      math.max(padding.bottom, viewInsets.bottom) -
      screenMargin;
  final usableWidth = math.max(0.0, maxRight - minLeft);
  final usableHeight = math.max(0.0, maxBottom - minTop);

  final width = math.min(popupWidth, usableWidth);
  final maximumHeight = math.min(popupMaxHeight, usableHeight);
  final spaceAbove = math.max(
    0.0,
    math.min(anchorRect.top - anchorGap, maxBottom) - minTop,
  );
  final spaceBelow = math.max(
    0.0,
    maxBottom - math.max(anchorRect.bottom + anchorGap, minTop),
  );
  final openAbove =
      spaceAbove >= math.min(maximumHeight, 240) || spaceAbove >= spaceBelow;
  final availableHeight = openAbove ? spaceAbove : spaceBelow;
  final height = math.min(
    math.min(desiredHeight, maximumHeight),
    availableHeight,
  );

  final maxLeft = math.max(minLeft, maxRight - width);
  final left = anchorRect.left.clamp(minLeft, maxLeft).toDouble();
  final preferredTop = openAbove
      ? anchorRect.top - anchorGap - height
      : anchorRect.bottom + anchorGap;
  final maxTop = math.max(minTop, maxBottom - height);
  final top = preferredTop.clamp(minTop, maxTop).toDouble();

  return _ModelSelectorPopoverPlacement(
    left: left,
    top: top,
    width: width,
    height: height,
    openAbove: openAbove,
  );
}

class _ModelSelectorPopover extends StatefulWidget {
  final Rect anchorRect;
  final bool providerLocked;
  final VoidCallback onClose;

  const _ModelSelectorPopover({
    required this.anchorRect,
    required this.providerLocked,
    required this.onClose,
  });

  @override
  State<_ModelSelectorPopover> createState() => _ModelSelectorPopoverState();
}

class _ModelSelectorPopoverState extends State<_ModelSelectorPopover> {
  final TextEditingController _search = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  final ScrollController _listScroll = ScrollController();
  final Map<String, FocusNode> _railFocusNodes = {};
  bool _railHasFocus = false;
  String _query = '';
  String _browseKey = '';
  int _highlightIndex = 0;
  bool _initialized = false;
  bool _visible = false;
  double _lastBrowseHeight = 0;
  double? _frozenSearchHeight;

  @override
  void initState() {
    super.initState();
    _searchFocus.addListener(_searchFocusChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _visible = true);
      if (!_usesTouchKeyboard(context)) _searchFocus.requestFocus();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final state = context.read<AppState>();
    final store = context.read<ThreadStore?>();
    final activeProvider = store?.selectedProvider ?? state.selectedProvider;
    _browseKey = !widget.providerLocked && _hasPickableFavorite(state)
        ? _favoritesPickerKey
        : activeProvider;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(state.ensureModelsFor(activeProvider, threadStore: store));
      unawaited(state.preloadModelCatalogs());
    });
  }

  @override
  void dispose() {
    _searchFocus.removeListener(_searchFocusChanged);
    _search.dispose();
    _searchFocus.dispose();
    _listScroll.dispose();
    for (final node in _railFocusNodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  bool _hasPickableFavorite(AppState state) {
    if (!state.hasFavoriteModels) return false;
    for (final provider in state.providers) {
      if (!provider.enabled || !provider.isAvailable) continue;
      for (final model in state.modelsForProvider(provider.id)) {
        if (state.isFavoriteModel(provider.id, model.id)) return true;
      }
    }
    return false;
  }

  FocusNode _railFocusNode(String key) {
    return _railFocusNodes.putIfAbsent(key, () {
      final node = FocusNode();
      node.addListener(() {
        final hasFocus = _railFocusNodes.values.any((node) => node.hasFocus);
        if (hasFocus == _railHasFocus) return;
        _railHasFocus = hasFocus;
      });
      return node;
    });
  }

  void _searchFocusChanged() {
    if (mounted) setState(() {});
  }

  List<ProviderInfo> _orderedProviders(AppState state, String activeProvider) {
    final providers = state.providers.where((p) => p.enabled).toList();
    if (!widget.providerLocked) return providers;
    providers.sort((a, b) {
      final aActive = a.id == activeProvider ? 0 : 1;
      final bActive = b.id == activeProvider ? 0 : 1;
      return aActive.compareTo(bActive);
    });
    return providers;
  }

  List<_ModelPickerItem> _allItems(
    AppState state,
    List<ProviderInfo> providers,
  ) {
    return [
      for (final provider in providers)
        for (final model in state.modelsForProvider(provider.id))
          _ModelPickerItem(provider: provider, model: model),
    ];
  }

  List<_ModelPickerItem> _visibleItems(AppState state, ThreadStore? store) {
    final activeProvider = store?.selectedProvider ?? state.selectedProvider;
    final providers = _orderedProviders(state, activeProvider);
    var all = _allItems(state, providers);
    if (widget.providerLocked) {
      all = all.where((item) => item.provider.id == activeProvider).toList();
    }
    if (_query.trim().isNotEmpty) {
      return _rankModelPickerItems(
        all,
        _query,
        (item) => state.isFavoriteModel(item.provider.id, item.model.id),
      );
    }

    Iterable<_ModelPickerItem> visible;
    if (_browseKey == _favoritesPickerKey) {
      visible = all.where(
        (item) => state.isFavoriteModel(item.provider.id, item.model.id),
      );
    } else {
      visible = all.where((item) => item.provider.id == _browseKey);
    }
    final result = visible.toList();
    if (_browseKey != _favoritesPickerKey) {
      final favorites = result
          .where(
            (item) => state.isFavoriteModel(item.provider.id, item.model.id),
          )
          .toList();
      final rest = result
          .where(
            (item) => !state.isFavoriteModel(item.provider.id, item.model.id),
          )
          .toList();
      return [...favorites, ...rest];
    }
    return result;
  }

  int _tallestTabRowCount(AppState state, ThreadStore? store) {
    final activeProvider = store?.selectedProvider ?? state.selectedProvider;
    final providers = _orderedProviders(state, activeProvider);
    final counts = <String, int>{};
    var favorites = 0;
    for (final provider in providers) {
      if (widget.providerLocked && provider.id != activeProvider) continue;
      final models = state.modelsForProvider(provider.id);
      counts[provider.id] = models.length;
      favorites += models
          .where((model) => state.isFavoriteModel(provider.id, model.id))
          .length;
    }
    return math.max(favorites, counts.values.fold<int>(0, math.max));
  }

  double _browseHeight(AppState state, ThreadStore? store) {
    final rows = _tallestTabRowCount(state, store);
    return math.max(80, math.min(346.0, 61 + rows * 34.0));
  }

  void _handleSearchChanged(String value) {
    final wasSearching = _query.trim().isNotEmpty;
    final searching = value.trim().isNotEmpty;
    setState(() {
      if (!wasSearching && searching) {
        _frozenSearchHeight = _lastBrowseHeight;
      } else if (!searching) {
        _frozenSearchHeight = null;
      }
      _query = value;
      _highlightIndex = 0;
    });
  }

  int _effectiveHighlight(int count) {
    if (count == 0) return 0;
    return _highlightIndex.clamp(0, count - 1);
  }

  void _selectTab(String key) {
    if (_browseKey == key) return;
    setState(() {
      _browseKey = key;
      _highlightIndex = 0;
    });
    if (!_usesTouchKeyboard(context)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _searchFocus.requestFocus();
      });
    }
  }

  Future<void> _selectItem(_ModelPickerItem item) async {
    final state = context.read<AppState>();
    final store = context.read<ThreadStore?>();
    final activeProvider = store?.selectedProvider ?? state.selectedProvider;
    if (widget.providerLocked && item.provider.id != activeProvider) return;
    if (!item.provider.isAvailable) return;
    if (item.provider.id != activeProvider) {
      await state.setSelectedProvider(item.provider.id, threadStore: store);
    }
    state.setSelectedModel(item.model.id, threadStore: store);
    unawaited(state.saveThreadSettings(threadStore: store));
    widget.onClose();
  }

  void _moveHighlight(int delta) {
    final state = context.read<AppState>();
    final store = context.read<ThreadStore?>();
    final items = _visibleItems(state, store);
    if (items.isEmpty) return;
    final next =
        (_effectiveHighlight(items.length) + delta + items.length) %
        items.length;
    setState(() => _highlightIndex = next);
    if (_listScroll.hasClients) {
      final rowExtent = 30.0;
      final target = (next * rowExtent) - 90;
      final max = _listScroll.position.maxScrollExtent;
      _listScroll.animateTo(
        target.clamp(0.0, max),
        duration: const Duration(milliseconds: 80),
        curve: Curves.easeOut,
      );
    }
  }

  List<String> _enabledRailKeys(AppState state, ThreadStore? store) {
    final activeProvider = store?.selectedProvider ?? state.selectedProvider;
    return [
      _favoritesPickerKey,
      for (final provider in _orderedProviders(state, activeProvider))
        if (provider.isAvailable &&
            (!widget.providerLocked || provider.id == activeProvider))
          provider.id,
    ];
  }

  void _focusRailKey(String key) {
    _railFocusNode(key).requestFocus();
  }

  void _focusSelectedRailKey(AppState state, ThreadStore? store) {
    final keys = _enabledRailKeys(state, store);
    if (keys.isEmpty) return;
    _focusRailKey(keys.contains(_browseKey) ? _browseKey : keys.first);
  }

  void _moveRailFocus(int delta) {
    final state = context.read<AppState>();
    final store = context.read<ThreadStore?>();
    final keys = _enabledRailKeys(state, store);
    if (keys.isEmpty) return;
    var current = keys.indexWhere((key) => _railFocusNode(key).hasFocus);
    if (current < 0) {
      current = keys.indexOf(_browseKey);
    }
    if (current < 0) current = delta > 0 ? -1 : 0;
    final next = (current + delta + keys.length) % keys.length;
    _focusRailKey(keys[next]);
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      widget.onClose();
      return KeyEventResult.handled;
    }
    if (_railHasFocus) {
      if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
        _moveRailFocus(1);
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
        _moveRailFocus(-1);
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
        _searchFocus.requestFocus();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    final state = context.read<AppState>();
    final store = context.read<ThreadStore?>();
    final shiftPressed =
        HardwareKeyboard.instance.logicalKeysPressed.contains(
          LogicalKeyboardKey.shiftLeft,
        ) ||
        HardwareKeyboard.instance.logicalKeysPressed.contains(
          LogicalKeyboardKey.shiftRight,
        );
    final moveToRail =
        (event.logicalKey == LogicalKeyboardKey.arrowLeft &&
            !shiftPressed &&
            _query.isEmpty) ||
        (event.logicalKey == LogicalKeyboardKey.tab && shiftPressed);
    if (moveToRail &&
        _query.trim().isEmpty &&
        _orderedProviders(
          state,
          store?.selectedProvider ?? state.selectedProvider,
        ).isNotEmpty) {
      _focusSelectedRailKey(state, store);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      _moveHighlight(1);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      _moveHighlight(-1);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.enter) {
      final items = _visibleItems(state, store);
      if (items.isNotEmpty) {
        unawaited(_selectItem(items[_effectiveHighlight(items.length)]));
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final appL10n = l10n(context);
    final state = context.watch<AppState>();
    final store = context.read<ThreadStore?>();
    final activeProvider = store?.selectedProvider ?? state.selectedProvider;
    final activeModel = store?.selectedModel ?? state.selectedModel;
    final providers = _orderedProviders(state, activeProvider);
    final items = _visibleItems(state, store);
    final searching = _query.trim().isNotEmpty;
    final highlight = _effectiveHighlight(items.length);
    final media = MediaQuery.of(context);
    final emptyLabel = searching
        ? appL10n.noModelsFound
        : _browseKey == _favoritesPickerKey
        ? appL10n.noFavoritesYet
        : appL10n.noModelsFound;

    final content = Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(
              alpha: theme.brightness == Brightness.dark ? 0.48 : 0.2,
            ),
            blurRadius: 34,
            offset: const Offset(0, 14),
            spreadRadius: -14,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: Container(
            decoration: BoxDecoration(
              color: theme.colorScheme.surface.withValues(
                alpha: theme.brightness == Brightness.dark ? 0.86 : 0.94,
              ),
              border: Border.all(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.1),
              ),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                if (!searching && providers.isNotEmpty)
                  _ModelPickerSidebar(
                    providers: providers,
                    selectedKey: _browseKey,
                    activeProviderId: activeProvider,
                    providerLocked: widget.providerLocked,
                    focusNodeFor: _railFocusNode,
                    onSelect: _selectTab,
                    onAddProvider: state.isOwner
                        ? () {
                            final navigator = Navigator.of(context);
                            widget.onClose();
                            unawaited(
                              showProviderInstanceDialog(
                                navigator.context,
                                state,
                              ),
                            );
                          }
                        : null,
                  ),
                Expanded(
                  child: Container(
                    color: theme.colorScheme.surfaceContainerLow.withValues(
                      alpha: theme.brightness == Brightness.dark ? 0.26 : 0.46,
                    ),
                    child: Column(
                      children: [
                        _ModelSearchField(
                          controller: _search,
                          focusNode: _searchFocus,
                          onChanged: _handleSearchChanged,
                        ),
                        Expanded(
                          child: items.isEmpty
                              ? Center(
                                  child: Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Text(
                                      emptyLabel,
                                      textAlign: TextAlign.center,
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(
                                            color: theme
                                                .colorScheme
                                                .onSurfaceVariant,
                                          ),
                                    ),
                                  ),
                                )
                              : Scrollbar(
                                  controller: _listScroll,
                                  child: ListView.separated(
                                    controller: _listScroll,
                                    padding: const EdgeInsets.fromLTRB(
                                      8,
                                      6,
                                      2,
                                      6,
                                    ),
                                    itemCount: items.length,
                                    separatorBuilder: (_, _) =>
                                        const SizedBox(height: 2),
                                    itemBuilder: (context, index) {
                                      final item = items[index];
                                      final favorite = state.isFavoriteModel(
                                        item.provider.id,
                                        item.model.id,
                                      );
                                      return _ModelListRow(
                                        key: ValueKey(item.key),
                                        item: item,
                                        providers: providers,
                                        selected:
                                            item.provider.id ==
                                                activeProvider &&
                                            item.model.id == activeModel,
                                        highlighted: index == highlight,
                                        favorite: favorite,
                                        favoriteStarOnHover:
                                            !searching &&
                                            _browseKey == _favoritesPickerKey,
                                        enabled:
                                            item.provider.isAvailable &&
                                            (!widget.providerLocked ||
                                                item.provider.id ==
                                                    activeProvider),
                                        onTap: () =>
                                            unawaited(_selectItem(item)),
                                        onToggleFavorite: () =>
                                            state.toggleFavoriteModel(
                                              item.provider.id,
                                              item.model.id,
                                            ),
                                        onHighlightChanged: (_) => setState(
                                          () => _highlightIndex = index,
                                        ),
                                      );
                                    },
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    return Focus(
      onKeyEvent: _handleKey,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final viewportSize =
              constraints.hasBoundedWidth && constraints.hasBoundedHeight
              ? constraints.biggest
              : media.size;
          final usableHeight = math.max(
            0.0,
            viewportSize.height -
                math.max(media.padding.top, media.viewInsets.top) -
                math.max(media.padding.bottom, media.viewInsets.bottom) -
                16.0,
          );
          final maximumHeight = math.min(346.0, usableHeight);
          final browseHeight = math.min(
            maximumHeight,
            _browseHeight(state, store),
          );
          _lastBrowseHeight = browseHeight;
          final desiredHeight = searching
              ? (_frozenSearchHeight ?? browseHeight)
              : browseHeight;
          final placement = _computeModelSelectorPopoverPlacement(
            anchorRect: widget.anchorRect,
            viewportSize: viewportSize,
            desiredHeight: desiredHeight,
            padding: media.padding,
            viewInsets: media.viewInsets,
          );
          final positionedContent = AnimatedOpacity(
            opacity: _visible ? 1 : 0,
            duration: const Duration(milliseconds: 110),
            child: AnimatedScale(
              scale: _visible ? 1 : 0.98,
              duration: const Duration(milliseconds: 110),
              alignment: placement.openAbove
                  ? Alignment.bottomLeft
                  : Alignment.topLeft,
              child: SizedBox(
                width: placement.width,
                height: placement.height,
                child: Material(
                  key: const Key('model_selector_popover'),
                  type: MaterialType.transparency,
                  child: content,
                ),
              ),
            ),
          );

          return Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onClose,
                  child: const SizedBox.expand(),
                ),
              ),
              Positioned(
                left: placement.left,
                top: placement.top,
                child: positionedContent,
              ),
            ],
          );
        },
      ),
    );
  }
}
