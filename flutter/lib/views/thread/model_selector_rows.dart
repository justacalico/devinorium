part of '../thread_page.dart';

class _ModelPickerItem {
  final ProviderInfo provider;
  final ModelInfo model;

  const _ModelPickerItem({required this.provider, required this.model});

  String get key => '${provider.id}:${model.id}';
}

class _ModelSearchField extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;

  const _ModelSearchField({
    required this.controller,
    required this.focusNode,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final focused = focusNode.hasFocus;
    final borderColor = focused
        ? theme.colorScheme.primary
        : theme.colorScheme.outline.withValues(alpha: 0.45);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        padding: const EdgeInsets.only(bottom: 6),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: borderColor)),
        ),
        child: Row(
          children: [
            Icon(
              Icons.search,
              size: 16,
              color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.55),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: TextField(
                controller: controller,
                focusNode: focusNode,
                autofocus: !_usesTouchKeyboard(context),
                onChanged: onChanged,
                cursorHeight: 16,
                style: theme.textTheme.bodyMedium?.copyWith(
                  height: 26 / (theme.textTheme.bodyMedium?.fontSize ?? 14),
                ),
                decoration: InputDecoration(
                  hintText: l10n(context).searchModels,
                  hintStyle: theme.textTheme.bodyMedium?.copyWith(
                    height: 26 / (theme.textTheme.bodyMedium?.fontSize ?? 14),
                    color: theme.colorScheme.onSurfaceVariant.withValues(
                      alpha: 0.72,
                    ),
                  ),
                  isCollapsed: true,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

bool _usesTouchKeyboard(BuildContext context) {
  final platform = Theme.of(context).platform;
  final mobilePlatform =
      platform == TargetPlatform.android || platform == TargetPlatform.iOS;
  return mobilePlatform && MediaQuery.sizeOf(context).shortestSide < 600;
}

class _ModelListRow extends StatelessWidget {
  final _ModelPickerItem item;
  final bool selected;
  final bool highlighted;
  final bool favorite;
  final bool favoriteStarOnHover;
  final bool enabled;
  final VoidCallback onTap;
  final VoidCallback onToggleFavorite;
  final ValueChanged<bool> onHighlightChanged;
  final List<ProviderInfo> providers;

  const _ModelListRow({
    super.key,
    required this.item,
    required this.selected,
    required this.highlighted,
    required this.favorite,
    required this.favoriteStarOnHover,
    required this.enabled,
    required this.onTap,
    required this.onToggleFavorite,
    required this.onHighlightChanged,
    required this.providers,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final appL10n = l10n(context);
    final showFavoriteStar = favorite && !favoriteStarOnHover;
    final platform = Theme.of(context).platform;
    final coarsePointer =
        platform == TargetPlatform.android || platform == TargetPlatform.iOS;
    final revealStar = showFavoriteStar || highlighted || coarsePointer;
    final starColor = favorite
        ? SemanticColors.of(context).warning
        : theme.colorScheme.onSurfaceVariant;
    return MouseRegion(
      onEnter: (_) => onHighlightChanged(true),
      child: Material(
        color: highlighted
            ? theme.colorScheme.onSurface.withValues(alpha: 0.09)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(4),
        child: InkWell(
          borderRadius: BorderRadius.circular(4),
          onTap: enabled ? onTap : null,
          child: Opacity(
            opacity: enabled ? 1 : 0.64,
            child: SizedBox(
              height: 28,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  children: [
                    _ProviderPickerIcon(
                      provider: item.provider,
                      providers: providers,
                      size: 16,
                      color: theme.colorScheme.onSurfaceVariant,
                      compact: true,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              item.model.label.isNotEmpty
                                  ? item.model.label
                                  : item.model.id,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w400,
                                height: 1.375,
                              ),
                            ),
                          ),
                          if (selected) ...[
                            const SizedBox(width: 6),
                            Icon(
                              Icons.check,
                              size: 14,
                              color: theme.colorScheme.onSurface,
                            ),
                          ],
                          if (item.model.isNew) ...[
                            const SizedBox(width: 6),
                            const _NewModelBadge(),
                          ],
                        ],
                      ),
                    ),
                    SizedBox(
                      width: 22,
                      height: 22,
                      child: AnimatedOpacity(
                        duration: const Duration(milliseconds: 100),
                        opacity: revealStar ? 1 : 0,
                        child: IconButton(
                          tooltip: favorite
                              ? appL10n.removeFromFavorites
                              : appL10n.addToFavorites,
                          padding: EdgeInsets.zero,
                          visualDensity: VisualDensity.compact,
                          iconSize: coarsePointer ? 14 : 12,
                          onPressed: enabled ? onToggleFavorite : null,
                          icon: Icon(
                            favorite ? Icons.star : Icons.star_border,
                            color: starColor,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NewModelBadge extends StatelessWidget {
  const _NewModelBadge();

  @override
  Widget build(BuildContext context) {
    final color = SemanticColors.of(context).info;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        border: Border.all(color: color.withValues(alpha: 0.35)),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Text(
        l10n(context).newLabel,
        style: TextStyle(
          color: color,
          fontSize: 9,
          fontWeight: FontWeight.w700,
          height: 1,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}
