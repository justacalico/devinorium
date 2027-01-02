part of '../settings_page.dart';

class _PersonalizationSection extends StatelessWidget {
  final AppState state;

  const _PersonalizationSection({required this.state});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = l10n(context);
    final themeProvider = context.watch<ThemeProvider>();
    final choice = themeProvider.choice;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionCard(
          title: l.appearance,
          children: [
            Row(
              children: [
                Text(
                  l.theme,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: _ThemeSelector(
                    choice: choice,
                    onSelected: (value) =>
                        _onThemeSelected(context, value, themeProvider),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Text(
                  l.language,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: DropdownButton<String>(
                    key: const Key('settings_language_dropdown'),
                    value: state.language,
                    isExpanded: true,
                    underline: const SizedBox.shrink(),
                    items: [
                      DropdownMenuItem(value: 'system', child: Text(l.system)),
                      DropdownMenuItem(
                        value: 'en',
                        child: Text(l.languageEnglish),
                      ),
                      DropdownMenuItem(
                        value: 'zh',
                        child: Text(l.languageSimplifiedChinese),
                      ),
                    ],
                    onChanged: (value) {
                      if (value != null) state.setLanguage(value);
                    },
                  ),
                ),
              ],
            ),
          ],
        ),
        _SectionCard(
          title: l.settingsDefaults,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l.defaultPermissionLevel,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        l.defaultPermissionLevelHint,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 16),
                Selector<AppState, String>(
                  selector: (_, s) => s.defaultPermission,
                  builder: (context, permission, _) =>
                      _DefaultPermissionDropdown(
                        value: permission,
                        state: state,
                      ),
                ),
              ],
            ),
            if (state.user?.supportsIsolatedWorkspaces == true) ...[
              SwitchListTile(
                key: const Key('isolated_workspaces_enabled'),
                title: Text(l.isolatedWorkspaces),
                subtitle: Text(l.isolatedWorkspacesDescription),
                value: state.isolatedWorkspacesEnabled,
                onChanged: (v) => state.setIsolatedWorkspacesEnabled(v),
              ),
              if (state.isolatedWorkspacesEnabled)
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        l.isolationPinnedMachine,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    DropdownButton<String>(
                      key: const Key('default_thread_isolation'),
                      value: state.defaultThreadIsolation == 'host'
                          ? 'host'
                          : 'isolated',
                      underline: const SizedBox.shrink(),
                      items: [
                        for (final (id, label) in isolationModeLabels(l))
                          DropdownMenuItem(value: id, child: Text(label)),
                      ],
                      onChanged: (value) {
                        if (value != null) {
                          state.setDefaultThreadIsolation(value);
                        }
                      },
                    ),
                  ],
                ),
              if (isolationFailureText(l, state.globalError)
                  case final failure?)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    failure,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ),
            ],
          ],
        ),
        _SectionCard(
          title: l.notifications,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l.completionNotifications),
              subtitle: Text(l.completionNotificationsDescription),
              value: state.notificationsEnabled,
              onChanged: (v) => state.setNotificationsEnabled(v),
            ),
            _NotificationPermissionHint(state: state),
            if (state.multiWindowSupported)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(l.multipleWindows),
                subtitle: Text(l.multipleWindowsDescription),
                value: state.multiWindowEnabled,
                onChanged: (v) => state.setMultiWindowEnabled(v),
              ),
            if (state.pushSupported)
              _PushTile(state: state)
            else if (!kIsWeb)
              const SizedBox.shrink()
            else
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  l.pushNotificationsUnsupported,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
        const _PanelLayoutBlock(),
      ],
    );
  }

  Future<void> _onThemeSelected(
    BuildContext context,
    _ThemeMenuItem? item,
    ThemeProvider themeProvider,
  ) async {
    if (item == null) return;
    switch (item) {
      case _ThemeMenuItem.system:
        await themeProvider.selectSystem();
      case _ThemeMenuItem.light:
        await themeProvider.selectBuiltIn(BuiltInThemes.lightId);
      case _ThemeMenuItem.dark:
        await themeProvider.selectBuiltIn(BuiltInThemes.darkId);
      case _ThemeMenuItem.oled:
        await themeProvider.selectBuiltIn(BuiltInThemes.oledId);
    }
  }
}

class _PanelLayoutBlock extends StatelessWidget {
  const _PanelLayoutBlock();

  @override
  Widget build(BuildContext context) {
    final store = context.watch<LayoutStore?>();
    if (store == null) return const SizedBox.shrink();
    final l = l10n(context);
    final state = context.read<AppState>();
    final theme = Theme.of(context);
    return _SectionCard(
      title: l.panelLayout,
      children: [
        Text(
          l.panelLayoutHint,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          key: const Key('panel_layout_open'),
          onPressed: () {
            final workspace = state.appMode == AppMode.editor
                ? DockWorkspace.editor
                : DockWorkspace.agents;
            showPanelLayoutDialog(
              context: context,
              store: store,
              workspace: workspace,
              onReset: () => resetWorkspace(
                state: state,
                store: store,
                workspace: workspace,
              ),
              setOpen: (panel, open) => applyPanelOpen(
                state: state,
                store: store,
                workspace: workspace,
                panel: panel,
                open: open,
              ),
            );
          },
          child: Text(l.panelLayout),
        ),
      ],
    );
  }
}

class _DefaultPermissionDropdown extends StatelessWidget {
  final String value;
  final AppState state;

  const _DefaultPermissionDropdown({required this.value, required this.state});

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final modes = permissionModeLabels(l);
    final items = [
      for (final (id, label) in modes)
        DropdownMenuItem<String>(value: id, child: Text(label)),
      if (!modes.any((m) => m.$1 == value))
        DropdownMenuItem<String>(value: value, child: Text(value)),
    ];

    return DropdownButton<String>(
      key: const Key('settings_default_permission_dropdown'),
      value: value,
      underline: const SizedBox.shrink(),
      items: items,
      onChanged: (v) {
        if (v != null) state.setDefaultPermission(v);
      },
    );
  }
}

/// Warning line under the notifications switch. Shown when the platform has
/// the permission hard-denied — the toggle alone cannot turn them back on —
/// and, with notifications enabled, when permission was never requested so
/// the toggle reads on but nothing can be delivered until the user allows it.
class _NotificationPermissionHint extends StatefulWidget {
  final AppState state;

  const _NotificationPermissionHint({required this.state});

  @override
  State<_NotificationPermissionHint> createState() =>
      _NotificationPermissionHintState();
}

class _NotificationPermissionHintState
    extends State<_NotificationPermissionHint> {
  late Future<String> _permission = widget.state.notificationPermissionState();

  Future<void> _request() async {
    // The tap is a user gesture, so re-applying the setting may raise the
    // browser permission prompt. Re-read the outcome so the hint switches to
    // the denied variant or disappears once granted.
    await widget.state.setNotificationsEnabled(true);
    if (mounted) {
      setState(() {
        _permission = widget.state.notificationPermissionState();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final theme = Theme.of(context);
    return FutureBuilder<String>(
      future: _permission,
      builder: (context, snapshot) {
        final permission = snapshot.data;
        final canPrompt =
            permission == 'default' && widget.state.notificationsEnabled;
        if (permission != 'denied' && !canPrompt) {
          return const SizedBox.shrink();
        }
        final color = canPrompt
            ? theme.colorScheme.onSurfaceVariant
            : theme.colorScheme.error;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(
            children: [
              Icon(Icons.notifications_off_outlined, size: 16, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  canPrompt
                      ? l.notificationPermissionRequest
                      : l.notificationPermissionDenied,
                  style: theme.textTheme.bodySmall?.copyWith(color: color),
                ),
              ),
              if (canPrompt)
                TextButton(
                  onPressed: _request,
                  child: Text(l.notificationPermissionAllow),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// The background-push row: subscription switch, live status, and a test
/// button once the server accepts the endpoint.
class _PushTile extends StatefulWidget {
  final AppState state;

  const _PushTile({required this.state});

  @override
  State<_PushTile> createState() => _PushTileState();
}

class _PushTileState extends State<_PushTile> {
  bool _busy = false;

  Future<void> _test() async {
    setState(() => _busy = true);
    try {
      final sent = await widget.state.sendTestPushNotification();
      if (!mounted) return;
      final l = l10n(context);
      showAppMessage(
        context,
        sent > 0 ? l.testNotificationSent : l.testNotificationFailed,
        kind: sent > 0 ? MessageKind.info : MessageKind.error,
      );
    } catch (_) {
      if (!mounted) return;
      showAppMessage(
        context,
        l10n(context).testNotificationFailed,
        kind: MessageKind.error,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final state = widget.state;
    final status = state.pushStatus;
    final subtitle = switch (status) {
      'denied' => l.notificationPermissionDenied,
      'unsupported' || 'unavailable' => l.pushNotificationsUnsupported,
      _ => l.pushNotificationsDescription,
    };
    return Column(
      children: [
        SwitchListTile(
          title: Text(l.pushNotifications),
          subtitle: Text(subtitle),
          value: state.pushEnabled && status == 'on',
          onChanged: _busy
              ? null
              : (v) async {
                  setState(() => _busy = true);
                  try {
                    await state.setPushEnabled(v);
                  } finally {
                    if (mounted) setState(() => _busy = false);
                  }
                },
        ),
        if (status == 'on')
          Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.only(right: 16),
              child: TextButton(
                onPressed: _busy ? null : _test,
                child: Text(l.sendTestNotification),
              ),
            ),
          ),
      ],
    );
  }
}

enum _ThemeMenuItem { system, light, dark, oled }

class _ThemeSelector extends StatelessWidget {
  final ThemeChoice choice;
  final ValueChanged<_ThemeMenuItem?> onSelected;

  const _ThemeSelector({required this.choice, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final value = switch (choice) {
      SystemThemeChoice() => _ThemeMenuItem.system,
      BuiltInThemeChoice(:final id) when id == BuiltInThemes.lightId =>
        _ThemeMenuItem.light,
      BuiltInThemeChoice(:final id) when id == BuiltInThemes.darkId =>
        _ThemeMenuItem.dark,
      BuiltInThemeChoice(:final id) when id == BuiltInThemes.oledId =>
        _ThemeMenuItem.oled,
      BuiltInThemeChoice() => null,
    };

    return DropdownButton<_ThemeMenuItem?>(
      key: const Key('settings_theme_dropdown'),
      value: value,
      isExpanded: true,
      underline: const SizedBox.shrink(),
      items: [
        DropdownMenuItem(value: _ThemeMenuItem.system, child: Text(l.system)),
        DropdownMenuItem(value: _ThemeMenuItem.light, child: Text(l.light)),
        DropdownMenuItem(value: _ThemeMenuItem.dark, child: Text(l.dark)),
        DropdownMenuItem(value: _ThemeMenuItem.oled, child: Text(l.oledTheme)),
      ],
      onChanged: onSelected,
    );
  }
}
