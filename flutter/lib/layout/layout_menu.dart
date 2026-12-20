import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n.dart';
import '../state/app_state.dart';
import 'dock_layout.dart';
import 'layout_store.dart';
import 'panel_actions.dart';
import 'panel_meta.dart';

Future<void> showPanelLayoutDialog({
  required BuildContext context,
  required LayoutStore store,
  required DockWorkspace workspace,
  required void Function(DockPanel panel, bool open) setOpen,
  required VoidCallback onReset,
}) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) {
      return ChangeNotifierProvider<LayoutStore>.value(
        value: store,
        child: _PanelLayoutDialog(
          workspace: workspace,
          setOpen: setOpen,
          onReset: onReset,
        ),
      );
    },
  );
}

class _PanelLayoutDialog extends StatefulWidget {
  const _PanelLayoutDialog({
    required this.workspace,
    required this.setOpen,
    required this.onReset,
  });

  final DockWorkspace workspace;
  final void Function(DockPanel panel, bool open) setOpen;
  final VoidCallback onReset;

  @override
  State<_PanelLayoutDialog> createState() => _PanelLayoutDialogState();
}

class _PanelLayoutDialogState extends State<_PanelLayoutDialog> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final store = context.watch<LayoutStore>();
    final layout = store.layoutFor(widget.workspace);
    final saved = store.savedFor(widget.workspace);
    return AlertDialog(
      title: Text(l.panelLayout),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l.panelLayoutHint,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              for (final panel in panelsFor(widget.workspace))
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: Icon(panelIcon(panel)),
                  title: Text(panelLabel(l, panel)),
                  value: layout.contains(panel),
                  onChanged: (open) => widget.setOpen(panel, open),
                ),
              const Divider(),
              TextField(
                controller: _name,
                decoration: InputDecoration(labelText: l.layoutName),
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _save(store),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton(
                  onPressed: () => _save(store),
                  child: Text(l.saveLayout),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                l.savedLayouts,
                style: Theme.of(context).textTheme.titleSmall,
              ),
              if (saved.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(l.noSavedLayouts),
                )
              else
                for (final item in saved)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(item.name),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: l.loadLayout,
                          icon: const Icon(Icons.download_outlined),
                          onPressed: () {
                            final state = Provider.of<AppState?>(
                              context,
                              listen: false,
                            );
                            if (state == null) {
                              store.loadSaved(item.id);
                              return;
                            }
                            applySavedLayout(
                              state: state,
                              store: store,
                              id: item.id,
                            );
                          },
                        ),
                        IconButton(
                          tooltip: l.delete,
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () => store.deleteSaved(item.id),
                        ),
                      ],
                    ),
                  ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            widget.onReset();
            Navigator.of(context).pop();
          },
          child: Text(l.resetLayout),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l.close),
        ),
      ],
    );
  }

  void _save(LayoutStore store) {
    store.saveAs(widget.workspace, _name.text);
    if (_name.text.trim().isNotEmpty) _name.clear();
  }
}
