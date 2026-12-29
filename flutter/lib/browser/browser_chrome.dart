import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/l10n.dart';
import 'browser_session.dart';
import 'browser_input.dart';
import 'browser_workspace.dart';

class BrowserChrome extends StatelessWidget {
  const BrowserChrome({
    super.key,
    required this.workspace,
    required this.onClose,
    required this.child,
  });

  final BrowserWorkspaceController workspace;
  final VoidCallback onClose;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final active = workspace.session.browser.activeTab;
    return Column(
      children: [
        BrowserTabStrip(workspace: workspace, onClose: onClose),
        BrowserAddressBar(workspace: workspace, tab: active),
        Expanded(child: child),
      ],
    );
  }
}

class BrowserTabStrip extends StatelessWidget {
  const BrowserTabStrip({
    super.key,
    required this.workspace,
    required this.onClose,
  });

  final BrowserWorkspaceController workspace;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final browser = workspace.session.browser;
    return Container(
      height: 38,
      color: theme.colorScheme.surfaceContainerHighest,
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.only(left: 6, top: 5),
              child: Row(
                children: [
                  for (final tab in browser.tabs)
                    Padding(
                      padding: const EdgeInsets.only(right: 3),
                      child: BrowserTabChip(
                        tab: tab,
                        active: tab.id == browser.activeTab?.id,
                        onSelect: () => workspace.selectTab(tab.id),
                        onClose: () => workspace.closeTab(tab.id),
                      ),
                    ),
                  IconButton(
                    key: const ValueKey('browserNewTabButton'),
                    tooltip: l10n(context).browserAddTab,
                    visualDensity: VisualDensity.compact,
                    iconSize: 18,
                    onPressed: workspace.openTab,
                    icon: const Icon(Icons.add),
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: l10n(context).browserHide,
            visualDensity: VisualDensity.compact,
            iconSize: 18,
            onPressed: onClose,
            icon: const Icon(Icons.close),
          ),
        ],
      ),
    );
  }
}

class BrowserTabChip extends StatelessWidget {
  const BrowserTabChip({
    super.key,
    required this.tab,
    required this.active,
    required this.onSelect,
    required this.onClose,
  });

  final BrowserTab tab;
  final bool active;
  final VoidCallback onSelect;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final foreground = active
        ? theme.colorScheme.onSurface
        : theme.colorScheme.onSurfaceVariant;
    final title = tab.title.isNotEmpty
        ? tab.title
        : tab.url.isNotEmpty
        ? Uri.tryParse(tab.url)?.host ?? tab.url
        : l10n(context).browserNewTab;
    return Material(
      color: active
          ? theme.colorScheme.surface
          : theme.colorScheme.surfaceContainerHighest,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(9)),
      child: InkWell(
        key: ValueKey('browserTab-${tab.id}'),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(9)),
        onTap: onSelect,
        child: Container(
          width: 178,
          height: 33,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              if (tab.loading)
                const SizedBox.square(
                  dimension: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                BrowserFavicon(tab: tab),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(color: foreground),
                ),
              ),
              SizedBox.square(
                dimension: 24,
                child: IconButton(
                  key: ValueKey('browserCloseTab-${tab.id}'),
                  tooltip: l10n(context).browserCloseTab,
                  padding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                  iconSize: 15,
                  onPressed: onClose,
                  icon: Icon(Icons.close, color: foreground),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class BrowserFavicon extends StatelessWidget {
  const BrowserFavicon({super.key, required this.tab});

  final BrowserTab tab;

  @override
  Widget build(BuildContext context) {
    final fallback = Icon(
      Icons.public,
      size: 15,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    final url = Uri.tryParse(tab.favicon);
    if (url == null || !(url.isScheme('http') || url.isScheme('https'))) {
      return fallback;
    }
    return Image.network(
      tab.favicon,
      width: 15,
      height: 15,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
      errorBuilder: (_, _, _) => fallback,
    );
  }
}

class BrowserAddressBar extends StatefulWidget {
  const BrowserAddressBar({super.key, required this.workspace, this.tab});

  final BrowserWorkspaceController workspace;
  final BrowserTab? tab;

  @override
  State<BrowserAddressBar> createState() => _BrowserAddressBarState();
}

class _BrowserAddressBarState extends State<BrowserAddressBar> {
  late final TextEditingController _controller;
  late final FocusNode _focus;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.tab?.url ?? '');
    _focus = FocusNode();
  }

  @override
  void didUpdateWidget(BrowserAddressBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_focus.hasFocus && widget.tab?.url != _controller.text) {
      _controller.value = TextEditingValue(
        text: widget.tab?.url ?? '',
        selection: TextSelection.collapsed(
          offset: (widget.tab?.url ?? '').length,
        ),
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _submit(String input) {
    final url = normalizeBrowserAddress(input);
    if (url.isEmpty) return;
    widget.workspace.openUrl(url);
    _focus.unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tab = widget.tab;
    final loading = tab?.loading == true;
    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 5),
      color: theme.colorScheme.surface,
      child: Row(
        children: [
          IconButton(
            key: const ValueKey('browserBackButton'),
            tooltip: l10n(context).browserBack,
            visualDensity: VisualDensity.compact,
            iconSize: 19,
            onPressed: tab?.canGoBack == true ? widget.workspace.goBack : null,
            icon: const Icon(Icons.arrow_back),
          ),
          IconButton(
            key: const ValueKey('browserForwardButton'),
            tooltip: l10n(context).browserForward,
            visualDensity: VisualDensity.compact,
            iconSize: 19,
            onPressed: tab?.canGoForward == true
                ? widget.workspace.goForward
                : null,
            icon: const Icon(Icons.arrow_forward),
          ),
          IconButton(
            key: const ValueKey('browserReloadButton'),
            tooltip: loading
                ? l10n(context).browserStop
                : l10n(context).browserReload,
            visualDensity: VisualDensity.compact,
            iconSize: 19,
            onPressed: loading
                ? widget.workspace.stopLoading
                : widget.workspace.reload,
            icon: Icon(loading ? Icons.close : Icons.refresh),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: TextField(
              key: const ValueKey('browserAddressField'),
              controller: _controller,
              focusNode: _focus,
              autocorrect: false,
              enableSuggestions: false,
              textInputAction: TextInputAction.go,
              onSubmitted: _submit,
              style: theme.textTheme.bodySmall,
              decoration: InputDecoration(
                isDense: true,
                hintText: l10n(context).browserAddressHint,
                prefixIcon: const Icon(Icons.lock_outline, size: 16),
                prefixIconConstraints: const BoxConstraints(
                  minWidth: 32,
                  minHeight: 24,
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 8,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: BorderSide.none,
                ),
                filled: true,
                fillColor: theme.colorScheme.surfaceContainerHighest,
              ),
            ),
          ),
          IconButton(
            key: const ValueKey('browserOpenExternalButton'),
            tooltip: l10n(context).browserOpenExternal,
            visualDensity: VisualDensity.compact,
            iconSize: 19,
            onPressed: tab == null || tab.url.isEmpty
                ? null
                : () {
                    final uri = Uri.tryParse(tab.url);
                    if (uri != null) unawaited(launchUrl(uri));
                  },
            icon: const Icon(Icons.open_in_new),
          ),
        ],
      ),
    );
  }
}
