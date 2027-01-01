part of '../settings_page.dart';

class _ArgumentEditorRow {
  final TextEditingController value;

  _ArgumentEditorRow([String text = ''])
    : value = TextEditingController(text: text);

  void dispose() {
    value.dispose();
  }
}

class _EnvEditorRow {
  final TextEditingController name;
  final TextEditingController value;
  bool sensitive;

  _EnvEditorRow({
    String nameText = '',
    String valueText = '',
    this.sensitive = false,
  }) : name = TextEditingController(text: nameText),
       value = TextEditingController(text: valueText);

  void dispose() {
    name.dispose();
    value.dispose();
  }
}

class _ModelEditorRow {
  final TextEditingController id;
  final TextEditingController label;
  final TextEditingController costTier;
  final TextEditingController family;
  final TextEditingController costSummary;
  final TextEditingController maxContextTokens;
  final TextEditingController maxOutputTokens;
  final TextEditingController defaultReasoningEffort;
  final TextEditingController supportedReasoningEfforts;
  bool isNew;
  bool isBeta;

  _ModelEditorRow({ModelInfo? model})
    : id = TextEditingController(text: model?.id ?? ''),
      label = TextEditingController(text: model?.label ?? ''),
      costTier = TextEditingController(text: model?.costTier ?? ''),
      family = TextEditingController(text: model?.family ?? ''),
      costSummary = TextEditingController(text: model?.costSummary ?? ''),
      maxContextTokens = TextEditingController(
        text: model == null || model.maxContextTokens == 0
            ? ''
            : '${model.maxContextTokens}',
      ),
      maxOutputTokens = TextEditingController(
        text: model == null || model.maxOutputTokens == 0
            ? ''
            : '${model.maxOutputTokens}',
      ),
      defaultReasoningEffort = TextEditingController(
        text: model?.defaultReasoningEffort ?? '',
      ),
      supportedReasoningEfforts = TextEditingController(
        text: model?.supportedReasoningEfforts.join(', ') ?? '',
      ),
      isNew = model?.isNew ?? false,
      isBeta = model?.isBeta ?? false;

  void dispose() {
    id.dispose();
    label.dispose();
    costTier.dispose();
    family.dispose();
    costSummary.dispose();
    maxContextTokens.dispose();
    maxOutputTokens.dispose();
    defaultReasoningEffort.dispose();
    supportedReasoningEfforts.dispose();
  }
}

class _ProviderInstanceDialog extends StatefulWidget {
  final AppState state;
  final ProviderInfo? instance;

  const _ProviderInstanceDialog({required this.state, this.instance});

  @override
  State<_ProviderInstanceDialog> createState() =>
      _ProviderInstanceDialogState();
}

class _ProviderInstanceDialogState extends State<_ProviderInstanceDialog> {
  final _formKey = GlobalKey<FormState>();
  final _displayName = TextEditingController();
  final _commandPath = TextEditingController();
  final List<_ArgumentEditorRow> _arguments = [];
  final List<_EnvEditorRow> _environment = [];
  final List<_ModelEditorRow> _models = [];
  String _driver = 'acp';
  String _icon = '';
  String _accentColor = '';
  bool _enabled = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final instance = widget.instance;
    if (instance != null) {
      _driver = instance.driver;
      _icon = instance.icon;
      _accentColor = instance.accentColor;
      _enabled = instance.enabled;
      _displayName.text = instance.displayName;
      _commandPath.text = instance.commandPath ?? '';
      for (final argument in instance.commandArgs) {
        _arguments.add(_ArgumentEditorRow(argument));
      }
      for (final env in instance.environment) {
        _environment.add(
          _EnvEditorRow(
            nameText: env.name,
            valueText: env.redacted ? '' : env.value,
            sensitive: env.sensitive,
          ),
        );
      }
      for (final model in instance.customModels) {
        _models.add(_ModelEditorRow(model: model));
      }
    }
    unawaited(widget.state.loadProviderDrivers());
  }

  @override
  void dispose() {
    _displayName.dispose();
    _commandPath.dispose();
    for (final row in _arguments) {
      row.dispose();
    }
    for (final row in _environment) {
      row.dispose();
    }
    for (final row in _models) {
      row.dispose();
    }
    super.dispose();
  }

  List<String> get _args => [for (final row in _arguments) row.value.text];

  List<Map<String, dynamic>> get _environmentPayload => [
    for (final row in _environment)
      if (row.name.text.trim().isNotEmpty)
        {
          'name': row.name.text.trim(),
          'sensitive': row.sensitive,
          if (!row.sensitive || row.value.text.isNotEmpty)
            'value': row.value.text,
        },
  ];

  List<Map<String, dynamic>> get _modelsPayload => [
    for (final row in _models)
      if (row.id.text.trim().isNotEmpty)
        {
          'id': row.id.text.trim(),
          'label': row.label.text.trim().isEmpty
              ? row.id.text.trim()
              : row.label.text.trim(),
          'cost_tier': row.costTier.text.trim(),
          'family': row.family.text.trim(),
          'cost_summary': row.costSummary.text.trim(),
          'max_context_tokens':
              int.tryParse(row.maxContextTokens.text.trim()) ?? 0,
          'max_output_tokens':
              int.tryParse(row.maxOutputTokens.text.trim()) ?? 0,
          'is_new': row.isNew,
          'is_beta': row.isBeta,
          'default_reasoning_effort': row.defaultReasoningEffort.text.trim(),
          'supported_reasoning_efforts': row.supportedReasoningEfforts.text
              .split(',')
              .map((effort) => effort.trim())
              .where((effort) => effort.isNotEmpty)
              .toList(),
        },
  ];

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final instance = widget.instance;
    var ok = false;
    if (instance == null) {
      final created = await widget.state.createProviderInstance(
        driver: _driver,
        displayName: _displayName.text,
        commandPath: _commandPath.text,
        commandArgs: _args,
        environment: _environmentPayload,
        customModels: _modelsPayload,
        icon: _icon,
        accentColor: _accentColor,
        enabled: _enabled,
      );
      ok = created != null;
    } else {
      ok = await widget.state.updateProviderInstance(
        instance.id,
        displayName: _displayName.text,
        commandPath: _commandPath.text,
        commandArgs: _args,
        environment: _environmentPayload,
        customModels: _modelsPayload,
        icon: _icon,
        accentColor: _accentColor,
        enabled: _enabled,
      );
    }
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _saving = false;
      _error = widget.state.globalError;
      if (_error?.isEmpty != false) _error = null;
    });
  }

  InputDecoration _decoration(String label, {String? hint}) => InputDecoration(
    labelText: label,
    hintText: hint,
    border: const OutlineInputBorder(),
    isDense: true,
  );

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final theme = Theme.of(context);
    final drivers = widget.state.providerDrivers;
    final editing = widget.instance != null;
    final driverItems = drivers.isEmpty
        ? const [ProviderDriverInfo(id: 'acp', name: 'Custom ACP')]
        : drivers;
    if (!driverItems.any((driver) => driver.id == _driver)) {
      _driver = driverItems.first.id;
    }
    final selectedDriver = driverItems.firstWhere(
      (driver) => driver.id == _driver,
    );
    final schemaFields = List<ProviderDriverField>.of(
      selectedDriver.configSchema,
    )..sort((a, b) => a.order.compareTo(b.order));
    var launchFields = schemaFields
        .where(
          (field) => field.key == 'commandPath' || field.key == 'commandArgs',
        )
        .toList();
    if (launchFields.isEmpty) {
      launchFields = const [
        ProviderDriverField(
          key: 'commandPath',
          label: 'Executable',
          required: true,
        ),
        ProviderDriverField(key: 'commandArgs', label: 'Arguments', order: 10),
      ];
    }
    final supportsCustomModels =
        schemaFields.isEmpty ||
        schemaFields.any((field) => field.key == 'customModels');
    final iconChoices = [
      ('', l.providerIconDriver),
      ('devin', 'Devin'),
      ('opencode', 'OpenCode'),
      ('codex', 'Codex'),
      ('grok', 'Grok'),
      ('gemini', 'Gemini'),
      ('agy', 'Antigravity'),
      ('robot', l.providerIconRobot),
      ('terminal', l.providerIconTerminal),
      ('code', l.providerIconCode),
      ('bolt', l.providerIconBolt),
      ('cloud', l.providerIconCloud),
    ];
    final colorChoices = [
      ('', l.providerColorDefault),
      ('#2962ff', l.providerColorBlue),
      ('#00897b', l.providerColorGreen),
      ('#f9a825', l.providerColorOrange),
      ('#8e24aa', l.providerColorPurple),
      ('#e53935', l.providerColorRed),
    ];

    return AlertDialog(
      title: Text(editing ? l.editProviderInstance : l.addProviderInstance),
      content: SizedBox(
        width: 560,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!editing) ...[
                  DropdownButtonFormField<String>(
                    errorBuilder: formErrorBuilder,
                    initialValue: _driver,
                    decoration: _decoration(l.providerDriver),
                    items: [
                      for (final driver in driverItems)
                        DropdownMenuItem(
                          value: driver.id,
                          child: Text(driver.name),
                        ),
                    ],
                    onChanged: _saving
                        ? null
                        : (value) {
                            if (value != null) setState(() => _driver = value);
                          },
                  ),
                  const SizedBox(height: 12),
                ],
                AppTextFormField(
                  controller: _displayName,
                  decoration: _decoration(l.name),
                  enabled: !_saving,
                  validator: (value) =>
                      value == null || value.trim().isEmpty ? l.required : null,
                ),
                const SizedBox(height: 12),
                CheckboxListTile(
                  key: const Key('provider_instance_enabled'),
                  value: _enabled,
                  onChanged: _saving
                      ? null
                      : (value) => setState(() => _enabled = value ?? true),
                  title: Text(l.enabled),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                ),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        errorBuilder: formErrorBuilder,
                        key: const Key('provider_instance_icon'),
                        initialValue:
                            iconChoices.any((item) => item.$1 == _icon)
                            ? _icon
                            : '',
                        isExpanded: true,
                        decoration: _decoration(l.providerIcon),
                        items: [
                          for (final item in iconChoices)
                            DropdownMenuItem(
                              value: item.$1,
                              child: Text(item.$2),
                            ),
                        ],
                        onChanged: _saving
                            ? null
                            : (value) => setState(() => _icon = value ?? ''),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        errorBuilder: formErrorBuilder,
                        key: const Key('provider_instance_color'),
                        initialValue:
                            colorChoices.any((item) => item.$1 == _accentColor)
                            ? _accentColor
                            : '',
                        isExpanded: true,
                        decoration: _decoration(l.providerAccentColor),
                        items: [
                          for (final item in colorChoices)
                            DropdownMenuItem(
                              value: item.$1,
                              child: Text(item.$2),
                            ),
                        ],
                        onChanged: _saving
                            ? null
                            : (value) =>
                                  setState(() => _accentColor = value ?? ''),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                for (final field in launchFields) ...[
                  if (field.key == 'commandPath')
                    AppTextFormField(
                      controller: _commandPath,
                      decoration: _decoration(l.command),
                      enabled: !_saving,
                      validator: (value) =>
                          field.required &&
                              (value == null || value.trim().isEmpty)
                          ? l.required
                          : null,
                    )
                  else if (field.key == 'commandArgs') ...[
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            l.providerArguments,
                            style: theme.textTheme.labelLarge,
                          ),
                        ),
                        TextButton.icon(
                          key: const Key('add_provider_instance_argument'),
                          onPressed: _saving
                              ? null
                              : () => setState(
                                  () => _arguments.add(_ArgumentEditorRow()),
                                ),
                          icon: const Icon(Icons.add, size: 16),
                          label: Text(l.addProviderArgument),
                        ),
                      ],
                    ),
                    Text(
                      l.providerArgumentsHint,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    for (var i = 0; i < _arguments.length; i++) ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              key: Key('provider_instance_arg_$i'),
                              controller: _arguments[i].value,
                              enabled: !_saving,
                              decoration: _decoration(l.providerArgument),
                            ),
                          ),
                          IconButton(
                            tooltip: l.delete,
                            onPressed: _saving
                                ? null
                                : () => setState(() {
                                    _arguments.removeAt(i).dispose();
                                  }),
                            icon: const Icon(Icons.delete_outline),
                          ),
                        ],
                      ),
                    ],
                  ],
                  const SizedBox(height: 12),
                ],
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        l.providerEnvironment,
                        style: theme.textTheme.labelLarge,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: _saving
                          ? null
                          : () => setState(
                              () => _environment.add(_EnvEditorRow()),
                            ),
                      icon: const Icon(Icons.add, size: 16),
                      label: Text(l.addEnvironmentVariable),
                    ),
                  ],
                ),
                for (var i = 0; i < _environment.length; i++) ...[
                  _EnvironmentEditor(
                    key: ObjectKey(_environment[i]),
                    row: _environment[i],
                    enabled: !_saving,
                    onChanged: () => setState(() {}),
                    onDelete: () => setState(() {
                      _environment.removeAt(i).dispose();
                    }),
                  ),
                  const SizedBox(height: 8),
                ],
                const SizedBox(height: 8),
                if (supportsCustomModels) ...[
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          l.providerCustomModels,
                          style: theme.textTheme.labelLarge,
                        ),
                      ),
                      TextButton.icon(
                        onPressed: _saving
                            ? null
                            : () => setState(
                                () => _models.add(_ModelEditorRow()),
                              ),
                        icon: const Icon(Icons.add, size: 16),
                        label: Text(l.addCustomModel),
                      ),
                    ],
                  ),
                  for (var i = 0; i < _models.length; i++) ...[
                    _ModelEditor(
                      key: ObjectKey(_models[i]),
                      row: _models[i],
                      enabled: !_saving,
                      onChanged: () => setState(() {}),
                      onDelete: () => setState(() {
                        _models.removeAt(i).dispose();
                      }),
                    ),
                    const SizedBox(height: 8),
                  ],
                ],
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  ErrorPrompt(message: _error!),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: Text(l.cancel),
        ),
        FilledButton(
          onPressed: _saving ? null : _submit,
          child: _saving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(l.save),
        ),
      ],
    );
  }
}

class _ModelEditor extends StatelessWidget {
  final _ModelEditorRow row;
  final bool enabled;
  final VoidCallback onChanged;
  final VoidCallback onDelete;

  const _ModelEditor({
    super.key,
    required this.row,
    required this.enabled,
    required this.onChanged,
    required this.onDelete,
  });

  InputDecoration decoration(String label, {String? hint}) => InputDecoration(
    labelText: label,
    hintText: hint,
    border: const OutlineInputBorder(),
    isDense: true,
  );

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        border: Border.all(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: row.id,
                  enabled: enabled,
                  decoration: decoration(l.modelId),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: row.label,
                  enabled: enabled,
                  decoration: decoration(l.modelLabel),
                ),
              ),
              IconButton(
                onPressed: enabled ? onDelete : null,
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: row.costTier,
                  enabled: enabled,
                  decoration: decoration(l.costTierLabel),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: row.family,
                  enabled: enabled,
                  decoration: decoration(l.modelFamily),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: row.costSummary,
            enabled: enabled,
            decoration: decoration(l.pricingLabel),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: row.maxContextTokens,
                  enabled: enabled,
                  keyboardType: TextInputType.number,
                  decoration: decoration(l.modelContextLabel),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: row.maxOutputTokens,
                  enabled: enabled,
                  keyboardType: TextInputType.number,
                  decoration: decoration(l.modelOutputLabel),
                ),
              ),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: CheckboxListTile(
                  value: row.isNew,
                  onChanged: enabled
                      ? (value) {
                          row.isNew = value ?? false;
                          onChanged();
                        }
                      : null,
                  title: Text(l.newLabel),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                ),
              ),
              Expanded(
                child: CheckboxListTile(
                  value: row.isBeta,
                  onChanged: enabled
                      ? (value) {
                          row.isBeta = value ?? false;
                          onChanged();
                        }
                      : null,
                  title: Text(l.beta),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                ),
              ),
            ],
          ),
          TextField(
            controller: row.defaultReasoningEffort,
            enabled: enabled,
            decoration: decoration(l.defaultReasoningEffort),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: row.supportedReasoningEfforts,
            enabled: enabled,
            decoration: decoration(
              l.supportedReasoningEfforts,
              hint: l.commaSeparatedHint,
            ),
          ),
        ],
      ),
    );
  }
}

class _EnvironmentEditor extends StatelessWidget {
  final _EnvEditorRow row;
  final bool enabled;
  final VoidCallback onChanged;
  final VoidCallback onDelete;

  const _EnvironmentEditor({
    super.key,
    required this.row,
    required this.enabled,
    required this.onChanged,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: TextField(
            controller: row.name,
            enabled: enabled,
            decoration: InputDecoration(
              labelText: l.environmentVariableName,
              border: const OutlineInputBorder(),
              isDense: true,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: TextField(
            controller: row.value,
            enabled: enabled,
            obscureText: row.sensitive,
            decoration: InputDecoration(
              labelText: l.environmentVariableValue,
              helperText: row.sensitive ? l.secretValueUnchanged : null,
              border: const OutlineInputBorder(),
              isDense: true,
            ),
          ),
        ),
        const SizedBox(width: 4),
        Column(
          children: [
            Checkbox(
              value: row.sensitive,
              onChanged: enabled
                  ? (value) {
                      row.sensitive = value ?? false;
                      onChanged();
                    }
                  : null,
            ),
            Text(
              l.secretEnvironmentVariable,
              style: Theme.of(context).textTheme.labelSmall,
            ),
          ],
        ),
        IconButton(
          onPressed: enabled ? onDelete : null,
          icon: const Icon(Icons.delete_outline),
        ),
      ],
    );
  }
}
