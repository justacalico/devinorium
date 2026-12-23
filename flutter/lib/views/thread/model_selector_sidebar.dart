part of '../thread_page.dart';

const String _favoritesPickerKey = 'favorites';

List<String> _providerInstanceWords(String label) {
  List<String> splitWords(String text) {
    return text
        .split(RegExp(r'\s+'))
        .map((word) => word.replaceAll(RegExp(r"^['’]+|['’]+$"), ''))
        .where(
          (word) =>
              word.isNotEmpty &&
              RegExp(r'[^\p{M}\u200d]', unicode: true).hasMatch(word),
        )
        .toList();
  }

  var words = splitWords(
    label.replaceAll(RegExp(r"[^\P{P}'’]+", unicode: true), ' '),
  );
  if (words.length == 1) {
    words = splitWords(
      words.first.replaceAllMapped(
        RegExp(r'(\p{Ll})(\p{Lu})', unicode: true),
        (match) => '${match[1]} ${match[2]}',
      ),
    );
  }
  return words;
}

String _firstProviderGlyph(String word) {
  if (word.isEmpty) return '';
  return String.fromCharCode(word.runes.first).toUpperCase();
}

String _providerInstanceInitials(String label) {
  final words = _providerInstanceWords(label);
  if (words.isEmpty) return '';
  if (words.length == 1) {
    return String.fromCharCodes(words.first.runes.take(2)).toUpperCase();
  }
  return words.take(2).map(_firstProviderGlyph).join();
}

List<String> _distinguishingProviderInitials(
  String displayName,
  List<String> groupNames,
) {
  final wordGroups = [
    for (final name in groupNames)
      _providerInstanceWords(name).map((word) => word.toLowerCase()).toList(),
  ];
  if (wordGroups.isEmpty) return const [];
  final first = wordGroups.first;
  var shared = 0;
  while (shared < first.length &&
      wordGroups.every(
        (words) => shared < words.length && words[shared] == first[shared],
      )) {
    shared++;
  }
  final words = _providerInstanceWords(displayName);
  final ownWords = words.skip(shared).toList();
  if (shared == 0 || ownWords.isEmpty) return const [];
  return [
    _providerInstanceInitials(ownWords.join(' ')),
    _firstProviderGlyph(words.first) + _firstProviderGlyph(ownWords.first),
    _firstProviderGlyph(words[shared - 1]) +
        _firstProviderGlyph(ownWords.first),
  ];
}

String _resolveProviderInstanceInitials(
  ProviderInfo provider,
  List<ProviderInfo> providers,
) {
  final initials = _providerInstanceInitials(provider.displayName);
  final siblings = providers
      .where(
        (candidate) =>
            candidate.driver == provider.driver &&
            (!provider.enabled || candidate.enabled),
      )
      .toList();
  final siblingInitials = [
    for (final sibling in siblings)
      _providerInstanceInitials(sibling.displayName),
  ];
  final taken = siblingInitials.toSet();
  for (var index = 0; index < siblings.length; index++) {
    final sibling = siblings[index];
    final own = siblingInitials[index];
    final groupIndexes = [
      for (var other = 0; other < siblings.length; other++)
        if (siblingInitials[other] == own) other,
    ];
    var resolved = own;
    if (groupIndexes.length > 1) {
      final candidates = _distinguishingProviderInitials(sibling.displayName, [
        for (final groupIndex in groupIndexes) siblings[groupIndex].displayName,
      ]);
      resolved = candidates.firstWhere(
        (candidate) => candidate.isNotEmpty && !taken.contains(candidate),
        orElse: () => own,
      );
    }
    taken.add(resolved);
    if (sibling.id == provider.id) return resolved;
  }
  return initials;
}

class _ProviderPickerIcon extends StatelessWidget {
  final ProviderInfo provider;
  final List<ProviderInfo> providers;
  final double size;
  final Color? color;
  final bool compact;

  const _ProviderPickerIcon({
    required this.provider,
    required this.providers,
    required this.size,
    this.color,
    this.compact = false,
  });

  bool get _needsInstanceBadge {
    if (parseProviderAccentColor(provider.accentColor) != null) return true;
    final matching = providers
        .where((entry) => entry.driver == provider.driver)
        .length;
    return matching > 1;
  }

  String get _badgeText =>
      _resolveProviderInstanceInitials(provider, providers);

  TextStyle _badgeTextStyle(Color foreground) => TextStyle(
    color: foreground,
    fontSize: compact ? 9 : 10,
    fontWeight: FontWeight.w700,
    height: 1,
    letterSpacing: 0.2,
  );

  Color _badgeForeground(Color? accent) {
    if (accent == null) return Colors.black;
    return ThemeData.estimateBrightnessForColor(accent) == Brightness.dark
        ? Colors.white
        : Colors.black;
  }

  Widget _badge(BuildContext context) {
    final theme = Theme.of(context);
    final accent = parseProviderAccentColor(provider.accentColor);
    final background =
        accent ??
        theme.colorScheme.onSurface.withValues(
          alpha: theme.brightness == Brightness.dark ? 0.24 : 0.1,
        );
    final foreground = accent == null
        ? theme.colorScheme.onSurface
        : _badgeForeground(accent);
    final height = compact ? 12.0 : 13.0;
    return Container(
      height: height,
      padding: EdgeInsets.symmetric(horizontal: compact ? 2.5 : 3),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: theme.colorScheme.surface, width: 1.5),
      ),
      child: Text(_badgeText, style: _badgeTextStyle(foreground)),
    );
  }

  double _measureBadgeWidth(BuildContext context) {
    final painter = TextPainter(
      text: TextSpan(text: _badgeText, style: _badgeTextStyle(Colors.black)),
      textDirection: Directionality.of(context),
      maxLines: 1,
    )..layout();
    final width = painter.width + (compact ? 5 : 6);
    painter.dispose();
    return width;
  }

  @override
  Widget build(BuildContext context) {
    final icon = ProviderIcon(
      providerId: provider.id,
      driver: provider.driver,
      icon: provider.icon,
      accentColor: provider.accentColor,
      size: size,
      color: color,
      semanticLabel: provider.displayName,
    );
    if (!_needsInstanceBadge) return icon;
    final badge = _badge(context);
    if (!compact) {
      return SizedBox(
        width: size,
        height: size,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(child: icon),
            Positioned(right: -2, bottom: -4, child: badge),
          ],
        ),
      );
    }

    final badgeWidth = _measureBadgeWidth(context);
    return SizedBox(
      width: size + badgeWidth - 4,
      height: size + 3,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(left: 0, top: 0, child: icon),
          Positioned(left: size - 4, bottom: 0, child: badge),
        ],
      ),
    );
  }
}

class _ModelPickerSidebar extends StatelessWidget {
  final List<ProviderInfo> providers;
  final String selectedKey;
  final String activeProviderId;
  final bool providerLocked;
  final FocusNode Function(String key) focusNodeFor;
  final ValueChanged<String> onSelect;
  final VoidCallback? onAddProvider;

  const _ModelPickerSidebar({
    required this.providers,
    required this.selectedKey,
    required this.activeProviderId,
    required this.providerLocked,
    required this.focusNodeFor,
    required this.onSelect,
    this.onAddProvider,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: 44,
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow.withValues(alpha: 0.42),
        border: Border(
          right: BorderSide(
            color: theme.colorScheme.outline.withValues(alpha: 0.34),
          ),
        ),
      ),
      child: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(4),
              child: Column(
                children: [
                  _ProviderRailButton(
                    tooltip: l10n(context).favorites,
                    selected: selectedKey == _favoritesPickerKey,
                    enabled: true,
                    key: const Key('model_provider_tab_favorites'),
                    focusNode: focusNodeFor(_favoritesPickerKey),
                    onTap: () => onSelect(_favoritesPickerKey),
                    child: Icon(
                      Icons.star,
                      size: 20,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Container(
                    height: 1,
                    color: theme.colorScheme.outline.withValues(alpha: 0.34),
                  ),
                  const SizedBox(height: 4),
                  for (var index = 0; index < providers.length; index++) ...[
                    _ProviderRailButton(
                      tooltip: _providerTooltip(context, providers[index]),
                      selected: selectedKey == providers[index].id,
                      enabled:
                          providers[index].isAvailable &&
                          (!providerLocked ||
                              providers[index].id == activeProviderId),
                      key: Key('model_provider_tab_${providers[index].id}'),
                      focusNode: focusNodeFor(providers[index].id),
                      onTap: () => onSelect(providers[index].id),
                      child: _ProviderPickerIcon(
                        provider: providers[index],
                        providers: providers,
                        size: 20,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    if (index < providers.length - 1) const SizedBox(height: 4),
                  ],
                ],
              ),
            ),
          ),
          if (onAddProvider != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
              child: _ProviderRailButton(
                tooltip: l10n(context).addProviderInstance,
                selected: false,
                enabled: true,
                key: const Key('model_provider_add'),
                onTap: onAddProvider!,
                bottomMargin: 0,
                child: Icon(
                  Icons.add,
                  size: 20,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }

  String _providerTooltip(BuildContext context, ProviderInfo provider) {
    if (provider.isAvailable) return provider.displayName;
    final message = provider.message?.trim() ?? '';
    if (message.isNotEmpty) return '${provider.displayName}: $message';
    return '${provider.displayName}: ${l10n(context).providerUnavailable}';
  }
}

class _ProviderRailButton extends StatelessWidget {
  final String tooltip;
  final bool selected;
  final bool enabled;
  final FocusNode? focusNode;
  final VoidCallback onTap;
  final Widget child;
  final double bottomMargin;

  const _ProviderRailButton({
    super.key,
    required this.tooltip,
    required this.selected,
    required this.enabled,
    this.focusNode,
    required this.onTap,
    required this.child,
    this.bottomMargin = 0,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: bottomMargin),
      child: Tooltip(
        message: tooltip,
        preferBelow: false,
        child: SizedBox(
          width: 36,
          height: 36,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: Material(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(6),
                  child: InkWell(
                    focusNode: focusNode,
                    borderRadius: BorderRadius.circular(6),
                    hoverColor: theme.colorScheme.onSurface.withValues(
                      alpha: 0.10,
                    ),
                    onTap: enabled ? onTap : null,
                    child: Opacity(
                      opacity: enabled ? 1 : 0.5,
                      child: Center(child: child),
                    ),
                  ),
                ),
              ),
              if (selected)
                Positioned(
                  right: -3,
                  top: 8,
                  bottom: 8,
                  child: Container(
                    width: 3,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
