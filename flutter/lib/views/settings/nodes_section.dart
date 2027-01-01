part of '../settings_page.dart';

/// Federation card under the Servers topic: satellite machines paired with
/// this hub. A satellite is a stateless runner; projects bound to it run
/// their agents, files, git and terminals on that machine. The card stays
/// hidden on servers without federation routes and for non-owners.
class _NodesSection extends StatelessWidget {
  const _NodesSection();

  Future<void> _rename(
    BuildContext context,
    AppState state,
    FederationNode node,
  ) async {
    final name = await showDialog<String>(
      context: context,
      builder: (context) => _RenameNodeDialog(initial: node.name),
    );
    if (name == null || !context.mounted) return;
    final error = await state.renameFederationNode(node.id, name);
    if (error != null && context.mounted) {
      state.setGlobalError(error);
    }
  }

  Future<void> _remove(
    BuildContext context,
    AppState state,
    FederationNode node,
  ) async {
    final l = l10n(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        content: Text(l.removeNodeConfirm(node.name)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l.delete),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final error = await state.removeFederationNode(node.id);
    if (error != null && context.mounted) {
      state.setGlobalError(error);
    }
  }

  Future<void> _repair(
    BuildContext context,
    AppState state,
    FederationNode node,
  ) async {
    final error = await state.repairFederationNode(node.id);
    if (error != null && context.mounted) {
      state.setGlobalError(error);
    }
  }

  Future<void> _update(
    BuildContext context,
    AppState state,
    FederationNode node,
  ) async {
    final l = l10n(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        content: Text(l.updateNodeConfirm(node.name)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l.updateNode),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final result = await state.updateFederationNode(node.id);
    if (!context.mounted) return;
    if (result.error != null) {
      state.setGlobalError(result.error!);
    } else {
      showAppMessage(
        context,
        l.nodeUpdateRestarting(node.name, result.version ?? ''),
        kind: MessageKind.success,
      );
    }
  }

  Future<void> _showLog(
    BuildContext context,
    AppState state,
    FederationNode node,
  ) async {
    List<FederationNodeLogEntry> entries;
    try {
      entries = await state.federationNodeLog(node.id);
    } catch (e) {
      if (context.mounted) state.setGlobalError('$e');
      return;
    }
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(node.name),
        content: SizedBox(
          width: 520,
          child: entries.isEmpty
              ? Text(l10n(context).machineSharingLogs)
              : SingleChildScrollView(
                  child: SelectableText(
                    entries.reversed
                        .map((e) => '${e.at}  ${e.message}')
                        .join('\n'),
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(fontFamily: 'monospace'),
                  ),
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l10n(context).close),
          ),
        ],
      ),
    );
  }

  Future<void> _openPairDialog(BuildContext context, AppState state) async {
    await showDialog<void>(
      context: context,
      builder: (context) => _PairNodeDialog(state: state),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = l10n(context);
    final state = context.read<AppState>();

    return Selector<
      AppState,
      ({List<FederationNode> nodes, bool supported, bool isOwner})
    >(
      selector: (_, s) => (
        nodes: s.federationNodes,
        supported: s.federationSupported,
        isOwner: s.isOwner,
      ),
      builder: (context, model, _) {
        if (!model.supported || !model.isOwner) {
          return const SizedBox.shrink();
        }

        return Column(
          children: [
            const _MachineSharingSection(),
            _SectionCard(
              title: l.federationNodes,
              children: [
                Text(
                  l.federationNodesHint,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                if (model.nodes.isEmpty)
                  Text(l.noNodesRegistered, style: theme.textTheme.bodyMedium)
                else
                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: model.nodes.length,
                    separatorBuilder: (context, index) =>
                        const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final node = model.nodes[index];
                      final details = [
                        if (node.version.isNotEmpty) 'v${node.version}',
                        if (!node.online && node.lastSeenAt.isNotEmpty)
                          _lastSeen(node.lastSeenAt, l),
                      ];
                      return ListTile(
                        key: Key('node_${node.id}'),
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.computer_outlined),
                        title: Row(
                          children: [
                            Flexible(
                              child: Text(
                                node.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            IconButton(
                              key: Key('node_rename_${node.id}'),
                              icon: const Icon(Icons.edit_outlined, size: 18),
                              tooltip: l.renameNode,
                              visualDensity: VisualDensity.compact,
                              onPressed: () =>
                                  unawaited(_rename(context, state, node)),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              node.online ? l.nodeOnline : l.nodeOffline,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: node.online
                                    ? SemanticColors.of(context).success
                                    : theme.colorScheme.error,
                              ),
                            ),
                          ],
                        ),
                        subtitle:
                            details.isEmpty && node.online && node.compatible
                            ? null
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (details.isNotEmpty)
                                    Text(
                                      details.join(' · '),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      softWrap: false,
                                      style: theme.textTheme.bodySmall,
                                    ),
                                  if (!node.online)
                                    Text(
                                      l.nodeOfflineHint,
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                            color: theme
                                                .colorScheme
                                                .onSurfaceVariant,
                                          ),
                                    ),
                                  if (!node.compatible)
                                    Text(
                                      l.nodeUpdateRecommended,
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                            color: theme.colorScheme.error,
                                          ),
                                    ),
                                ],
                              ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              key: Key('node_update_${node.id}'),
                              icon: const Icon(Icons.update),
                              tooltip: l.updateNode,
                              onPressed: node.online
                                  ? () =>
                                        unawaited(_update(context, state, node))
                                  : null,
                            ),
                            IconButton(
                              key: Key('node_repair_${node.id}'),
                              icon: const Icon(Icons.build_outlined),
                              tooltip: l.machineSharingRepair,
                              onPressed: () =>
                                  unawaited(_repair(context, state, node)),
                            ),
                            IconButton(
                              key: Key('node_log_${node.id}'),
                              icon: const Icon(Icons.receipt_long_outlined),
                              tooltip: l.machineSharingLogs,
                              onPressed: () =>
                                  unawaited(_showLog(context, state, node)),
                            ),
                            IconButton(
                              key: Key('node_remove_${node.id}'),
                              icon: const Icon(Icons.delete_outline),
                              tooltip: l.removeNode,
                              onPressed: () =>
                                  unawaited(_remove(context, state, node)),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.tonalIcon(
                    key: const Key('node_pair_button'),
                    icon: const Icon(Icons.link),
                    label: Text(l.pairNode),
                    onPressed: () => unawaited(_openPairDialog(context, state)),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  String _lastSeen(String rfc3339, AppLocalizations l) {
    final t = DateTime.tryParse(rfc3339);
    if (t == null) return '';
    return timeAgo(t.toLocal(), l);
  }
}

class _RenameNodeDialog extends StatefulWidget {
  const _RenameNodeDialog({required this.initial});

  final String initial;

  @override
  State<_RenameNodeDialog> createState() => _RenameNodeDialogState();
}

class _RenameNodeDialogState extends State<_RenameNodeDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final theme = Theme.of(context);
    final name = _controller.text.trim();
    return AlertDialog(
      title: Text(l.renameNode),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l.renameNodeHint,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('node_rename_field'),
            controller: _controller,
            autofocus: true,
            decoration: InputDecoration(
              labelText: l.name,
              border: const OutlineInputBorder(),
            ),
            onChanged: (_) => setState(() {}),
            onSubmitted: name.isEmpty
                ? null
                : (_) => Navigator.of(context).pop(name),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l.cancel),
        ),
        FilledButton(
          key: const Key('node_rename_save'),
          onPressed: name.isEmpty
              ? null
              : () => Navigator.of(context).pop(name),
          child: Text(l.save),
        ),
      ],
    );
  }
}

/// The pairing dialog. Nearby machines are discovered by the hub; manual
/// URL entry remains only as a fallback for machines outside the LAN.
class _PairNodeDialog extends StatefulWidget {
  const _PairNodeDialog({required this.state});

  final AppState state;

  @override
  State<_PairNodeDialog> createState() => _PairNodeDialogState();
}

class _PairNodeDialogState extends State<_PairNodeDialog> {
  final _urlController = TextEditingController();
  final _codeController = TextEditingController();
  final _sshHostController = TextEditingController();
  final _sshUserController = TextEditingController();
  final _sshPasswordController = TextEditingController();
  final _sshKeyController = TextEditingController();
  var _submitting = false;
  var _scanning = true;
  var _manual = false;
  var _sshOpen = false;
  var _sshBusy = false;
  String? _sshFingerprint;
  var _machines = <DiscoveredMachine>[];
  String? _selectedNodeId;
  String? _error;
  bool _discoveryFailed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_scan());
  }

  @override
  void dispose() {
    _urlController.dispose();
    _codeController.dispose();
    _sshHostController.dispose();
    _sshUserController.dispose();
    _sshPasswordController.dispose();
    _sshKeyController.dispose();
    super.dispose();
  }

  Future<void> _scan() async {
    try {
      final machines = await widget.state.discoverFederationMachines();
      if (!mounted) return;
      DiscoveredMachine? firstUnpaired;
      for (final machine in machines) {
        if (!machine.paired) {
          firstUnpaired = machine;
          break;
        }
      }
      setState(() {
        _machines = machines;
        _scanning = false;
        _discoveryFailed = false;
        _manual = _manual || machines.every((m) => m.paired);
      });
      if (_selectedNodeId == null &&
          _urlController.text.trim().isEmpty &&
          firstUnpaired != null) {
        _selectMachine(firstUnpaired);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _scanning = false;
        _discoveryFailed = true;
        _manual = true;
      });
    }
  }

  void _selectMachine(DiscoveredMachine machine) {
    if (machine.paired) return;
    setState(() {
      _selectedNodeId = machine.nodeId;
      _urlController.text = machine.url;
      _error = null;
    });
  }

  void _urlChanged(String raw) {
    final payload = parseMachinePairingPayload(raw);
    if (payload != null) {
      _urlController.text = payload.url;
      _codeController.text = payload.code;
    }
    setState(() => _error = null);
  }

  void _codeChanged(String raw) {
    final payload = parseMachinePairingPayload(raw);
    if (payload != null) {
      _urlController.text = payload.url;
      _codeController.text = payload.code;
    }
    setState(() => _error = null);
  }

  Future<void> _scanQr() async {
    final raw = await showPairingScanner(context);
    if (!mounted || raw == null) return;
    final scan = parseMachinePairingScan(raw);
    if (scan == null) return;
    setState(() {
      if (scan.url != null) _urlController.text = scan.url!;
      _codeController.text = scan.code;
      _error = null;
    });
  }

  Future<void> _submit() async {
    var url = _urlController.text.trim();
    final pasted = parseMachinePairingPayload(url);
    if (pasted != null) url = pasted.url;
    if (url.isNotEmpty && !url.contains('://')) {
      url = 'http://$url';
    }
    final pastedCode = parseMachinePairingPayload(_codeController.text.trim());
    final code =
        pasted?.code ?? pastedCode?.code ?? _codeController.text.trim();
    final l = l10n(context);
    if (url.isEmpty || code.isEmpty) {
      setState(() => _error = l.nodePairFieldsRequired);
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    final error = await widget.state.pairFederationNode(url: url, code: code);
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _submitting = false;
      _error = error;
    });
  }

  void _sshChanged(String _) {
    if (_sshFingerprint == null && _error == null) return;
    setState(() {
      _sshFingerprint = null;
      _error = null;
    });
  }

  Future<void> _probeSsh() async {
    final address = parseSshAddress(_sshHostController.text);
    if (address.host.isEmpty) return;
    setState(() {
      _sshBusy = true;
      _error = null;
      _sshFingerprint = null;
    });
    try {
      final fingerprint = await widget.state.sshMachineFingerprint(
        host: address.host,
        port: address.port,
      );
      if (!mounted) return;
      setState(() {
        _sshBusy = false;
        _sshFingerprint = fingerprint;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _sshBusy = false;
        _error = '$e';
      });
    }
  }

  Future<void> _pairSsh() async {
    final address = parseSshAddress(_sshHostController.text);
    final fingerprint = _sshFingerprint;
    if (address.host.isEmpty || fingerprint == null) return;
    setState(() {
      _sshBusy = true;
      _error = null;
    });
    final error = await widget.state.pairSshFederationNode(
      host: address.host,
      port: address.port,
      username: _sshUserController.text,
      fingerprint: fingerprint,
      password: _sshPasswordController.text,
      privateKey: _sshKeyController.text,
    );
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _sshBusy = false;
      _error = error;
    });
  }

  Widget _machineList(BuildContext context) {
    final l = l10n(context);
    final theme = Theme.of(context);
    final Widget content;
    if (_scanning) {
      content = Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 10),
            Text(l.scanningMachines),
          ],
        ),
      );
    } else if (_machines.isEmpty) {
      content = Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(
          _discoveryFailed ? l.machineDiscoveryFailed : l.noMachinesFound,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    } else {
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final machine in _machines)
            ListTile(
              key: Key('discovered_machine_${machine.nodeId}'),
              dense: true,
              contentPadding: EdgeInsets.zero,
              enabled: !machine.paired,
              leading: const Icon(Icons.computer_outlined, size: 22),
              trailing: machine.paired
                  ? const Icon(Icons.check_circle_outline, size: 20)
                  : Icon(
                      _selectedNodeId == machine.nodeId
                          ? Icons.radio_button_checked
                          : Icons.radio_button_off,
                      size: 20,
                    ),
              title: Text(machine.name),
              subtitle: Text(
                [
                  if (machine.version.isNotEmpty) 'v${machine.version}',
                  if (machine.paired) l.machineAlreadyPaired,
                ].join(' · '),
              ),
              onTap: () => _selectMachine(machine),
            ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(l.machinesNearby, style: theme.textTheme.labelLarge),
            ),
            IconButton(
              key: const Key('pair_scan_refresh'),
              tooltip: l.scanningMachines,
              onPressed: _scanning
                  ? null
                  : () {
                      setState(() => _scanning = true);
                      unawaited(_scan());
                    },
              icon: const Icon(Icons.refresh, size: 18),
            ),
          ],
        ),
        content,
      ],
    );
  }

  Widget _sshSection(BuildContext context) {
    final l = l10n(context);
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 24),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const Key('pair_ssh_toggle'),
            icon: Icon(_sshOpen ? Icons.expand_less : Icons.terminal, size: 18),
            label: Text(l.sshSetupTitle),
            onPressed: () => setState(() => _sshOpen = !_sshOpen),
          ),
        ),
        if (_sshOpen) ...[
          Text(
            l.sshSetupHint,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('pair_ssh_host'),
            controller: _sshHostController,
            enabled: !_sshBusy,
            decoration: InputDecoration(
              labelText: l.sshHost,
              hintText: '192.168.1.20',
              border: const OutlineInputBorder(),
            ),
            autocorrect: false,
            onChanged: _sshChanged,
          ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('pair_ssh_user'),
            controller: _sshUserController,
            enabled: !_sshBusy,
            decoration: InputDecoration(
              labelText: l.sshUsername,
              border: const OutlineInputBorder(),
            ),
            autocorrect: false,
            onChanged: _sshChanged,
          ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('pair_ssh_password'),
            controller: _sshPasswordController,
            enabled: !_sshBusy,
            obscureText: true,
            decoration: InputDecoration(
              labelText: l.sshPassword,
              border: const OutlineInputBorder(),
            ),
            autocorrect: false,
            onChanged: _sshChanged,
          ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('pair_ssh_key'),
            controller: _sshKeyController,
            enabled: !_sshBusy,
            minLines: 2,
            maxLines: 4,
            decoration: InputDecoration(
              labelText: l.sshPrivateKey,
              border: const OutlineInputBorder(),
            ),
            autocorrect: false,
            onChanged: _sshChanged,
          ),
          const SizedBox(height: 12),
          if (_sshFingerprint != null) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l.sshFingerprintHelp,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),
                  SelectableText(
                    _sshFingerprint!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontFamily: 'monospace',
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          Row(
            children: [
              if (_sshFingerprint == null)
                FilledButton.tonal(
                  key: const Key('pair_ssh_probe'),
                  onPressed: _sshBusy || _sshHostController.text.trim().isEmpty
                      ? null
                      : _probeSsh,
                  child: Text(l.sshCheckMachine),
                )
              else ...[
                TextButton(
                  key: const Key('pair_ssh_probe_again'),
                  onPressed: _sshBusy ? null : _probeSsh,
                  child: Text(l.sshCheckMachine),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  key: const Key('pair_ssh_submit'),
                  onPressed: _sshBusy || _sshUserController.text.trim().isEmpty
                      ? null
                      : _pairSsh,
                  child: Text(l.sshInstallPair),
                ),
              ],
              if (_sshBusy) ...[
                const SizedBox(width: 12),
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final theme = Theme.of(context);
    final canSubmit =
        _urlController.text.trim().isNotEmpty &&
        _codeController.text.trim().isNotEmpty &&
        !_submitting;
    return AlertDialog(
      title: Text(l.pairNodeTitle),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l.pairNodeHint,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              _machineList(context),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const Key('pair_advanced_toggle'),
                  icon: Icon(
                    _manual ? Icons.expand_less : Icons.expand_more,
                    size: 18,
                  ),
                  label: Text(l.advancedPairing),
                  onPressed: () => setState(() => _manual = !_manual),
                ),
              ),
              if (_manual) ...[
                const SizedBox(height: 8),
                TextField(
                  key: const Key('pair_url'),
                  controller: _urlController,
                  enabled: !_submitting,
                  decoration: InputDecoration(
                    labelText: l.nodeUrl,
                    hintText: 'http://machine:7878',
                    border: const OutlineInputBorder(),
                  ),
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  onChanged: _urlChanged,
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                key: const Key('pair_code'),
                controller: _codeController,
                enabled: !_submitting,
                decoration: InputDecoration(
                  labelText: l.pairingCode,
                  hintText: '123456',
                  border: const OutlineInputBorder(),
                  suffixIcon: pairingScannerSupported()
                      ? IconButton(
                          key: const Key('pair_scan_qr'),
                          tooltip: l.scanPairingQrCode,
                          onPressed: _submitting ? null : _scanQr,
                          icon: const Icon(Icons.qr_code_scanner),
                        )
                      : null,
                ),
                autocorrect: false,
                onChanged: _codeChanged,
              ),
              _sshSection(context),
              if (_error != null) ...[
                const SizedBox(height: 12),
                ErrorPrompt(message: _error!),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l.cancel),
        ),
        FilledButton(
          key: const Key('pair_submit'),
          onPressed: canSubmit ? _submit : null,
          child: _submitting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(l.pair),
        ),
      ],
    );
  }
}
