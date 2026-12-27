part of '../settings_page.dart';

class _WorktreeCleanupCard extends StatefulWidget {
  const _WorktreeCleanupCard();

  @override
  State<_WorktreeCleanupCard> createState() => _WorktreeCleanupCardState();
}

class _WorktreeCleanupCardState extends State<_WorktreeCleanupCard> {
  final _mergeDays = TextEditingController();
  final _idleDays = TextEditingController();
  final _diskThreshold = TextEditingController();
  final _diskTarget = TextEditingController();
  WorktreeCleanupSettings _settings = const WorktreeCleanupSettings();
  bool _loading = true;
  bool _busy = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_load());
    });
  }

  @override
  void dispose() {
    _mergeDays.dispose();
    _idleDays.dispose();
    _diskThreshold.dispose();
    _diskTarget.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final settings = await context
          .read<AppState>()
          .api
          .getWorktreeCleanupSettings();
      if (!mounted) return;
      setState(() {
        _settings = settings;
        _mergeDays.text = '${settings.mergeGraceDays}';
        _idleDays.text = '${settings.idleDays}';
        _diskThreshold.text = '${settings.diskThresholdPercent}';
        _diskTarget.text = '${settings.diskTargetPercent}';
        _loading = false;
        _error = '';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  Future<void> _save() async {
    final mergeDays = int.tryParse(_mergeDays.text.trim());
    final idleDays = int.tryParse(_idleDays.text.trim());
    final diskThreshold = int.tryParse(_diskThreshold.text.trim());
    final diskTarget = int.tryParse(_diskTarget.text.trim());
    final l = l10n(context);
    if (mergeDays == null ||
        idleDays == null ||
        diskThreshold == null ||
        diskTarget == null) {
      setState(() => _error = l.worktreeCleanupInvalid);
      return;
    }
    final next = _settings.copyWith(
      mergeGraceDays: mergeDays,
      idleDays: idleDays,
      diskThresholdPercent: diskThreshold,
      diskTargetPercent: diskTarget,
    );
    if (next.validate() != null) {
      setState(() => _error = l.worktreeCleanupInvalid);
      return;
    }
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      final saved = await context
          .read<AppState>()
          .api
          .setWorktreeCleanupSettings(next);
      if (!mounted) return;
      setState(() => _settings = saved);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _numberField(String label, TextEditingController controller) {
    return SizedBox(
      width: 160,
      child: TextField(
        controller: controller,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(
          labelText: label,
          isDense: true,
          border: const OutlineInputBorder(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final theme = Theme.of(context);
    return _SectionCard(
      title: l.worktreeCleanupTitle,
      children: [
        Text(
          l.worktreeCleanupDescription,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 12),
        if (_loading)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          )
        else ...[
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(l.worktreeCleanupMerge),
            value: _settings.mergeEnabled,
            onChanged: _busy
                ? null
                : (v) => setState(
                    () => _settings = _settings.copyWith(mergeEnabled: v),
                  ),
          ),
          _numberField(l.worktreeCleanupMergeDays, _mergeDays),
          const SizedBox(height: 12),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(l.worktreeCleanupIdle),
            value: _settings.idleEnabled,
            onChanged: _busy
                ? null
                : (v) => setState(
                    () => _settings = _settings.copyWith(idleEnabled: v),
                  ),
          ),
          _numberField(l.worktreeCleanupIdleDays, _idleDays),
          const SizedBox(height: 12),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(l.worktreeCleanupDisk),
            value: _settings.diskEnabled,
            onChanged: _busy
                ? null
                : (v) => setState(
                    () => _settings = _settings.copyWith(diskEnabled: v),
                  ),
          ),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _numberField(l.worktreeCleanupDiskThreshold, _diskThreshold),
              _numberField(l.worktreeCleanupDiskTarget, _diskTarget),
            ],
          ),
          const SizedBox(height: 16),
          if (_error.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                _error,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          FilledButton(
            key: const Key('worktree_cleanup_save'),
            onPressed: _busy ? null : _save,
            child: Text(l.apply),
          ),
        ],
      ],
    );
  }
}
