import 'package:flutter/foundation.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../application/chat_session.dart';
import '../application/model_library.dart';
import '../model/catalog.dart';
import '../model/model_selection.dart';
import '../model/model_transfer.dart';
import 'dialogs.dart';

class ModelsDialog extends StatefulWidget {
  const ModelsDialog({super.key, required this.agent});
  final ChatSession agent;

  @override
  State<ModelsDialog> createState() => _ModelsDialogState();
}

class _ModelsDialogState extends State<ModelsDialog> {
  ModelLibrary get models => widget.agent.models;
  late ModelPreference _choice = models.suggestedChoice;
  ModelInfo get model => _choice.model;
  String? _error;
  bool _working = false;

  Future<void> _guard(Future<void> Function() operation) async {
    if (_working) return;
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      await operation();
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _apply() async {
    await widget.agent.useModel(_choice);
    if (mounted) Navigator.pop(context);
  }

  Future<void> _delete() async {
    final selected = model;
    final partial = models.hasPartial(selected);
    if (!await confirm(
          context,
          title: partial ? 'Discard partial download?' : 'Delete model?',
          detail: partial
              ? 'Remove the saved portion of ${selected.name}? You can download it again later.'
              : 'Remove ${selected.name} and its local cache? Your chats will be kept.',
          action: 'Delete',
        ) ||
        !mounted) {
      return;
    }
    await widget.agent.removeModel(selected);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return ListenableBuilder(
      listenable: models,
      builder: (context, _) {
        final ready = models.isModelReady(model);
        final partial = models.hasPartial(model);
        final task = models.transfer(model);
        final error = _error ?? models.error(model);
        return AppDialog(
          title: 'Models',
          actions: [
            if (partial && task == null)
              IconButton(
                tooltip: 'Discard partial download',
                onPressed: _working ? null : () => _guard(_delete),
                icon: Icon(LucideIcons.trash2, color: colors.error),
              ),
            if (!models.supportsManagement)
              FilledButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Done'),
              )
            else if (task != null)
              ListenableBuilder(
                listenable: task,
                builder: (context, _) => TextButton(
                  onPressed: task.phase == TransferPhase.saving
                      ? null
                      : task.cancel,
                  child: const Text('Stop transfer'),
                ),
              )
            else if (ready) ...[
              IconButton(
                tooltip: 'Delete model',
                onPressed: _working ? null : () => _guard(_delete),
                icon: Icon(LucideIcons.trash2, color: colors.error),
              ),
              if (models.preference?.model == model)
                TextButton(
                  onPressed: _working
                      ? null
                      : () => _guard(widget.agent.unloadModel),
                  child: const Text('Unload'),
                ),
              if (models.available)
                FilledButton(
                  onPressed: _working ? null : () => _guard(_apply),
                  child: const Text('Use model'),
                ),
            ] else if (models.available) ...[
              TextButton.icon(
                onPressed: _working
                    ? null
                    : () => _guard(() => models.chooseImport(model)),
                icon: const Icon(LucideIcons.folderOpen, size: 17),
                label: const Text('Import'),
              ),
              FilledButton.icon(
                onPressed: _working ? null : () => models.download(model),
                icon: const Icon(LucideIcons.download, size: 17),
                label: Text(partial ? 'Resume' : 'Download'),
              ),
            ] else
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Close'),
              ),
          ],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!models.available)
                Container(
                  decoration: BoxDecoration(
                    color: colors.errorContainer.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  padding: const EdgeInsets.all(14),
                  child: Text(
                    'WebGPU is unavailable. Open this app in a WebGPU browser with hardware acceleration, or use the native app with a CPU model. You can still browse your chats.',
                    style: TextStyle(color: colors.onErrorContainer),
                  ),
                )
              else
                Text(
                  models.readOnlyNotice ??
                      (kIsWeb
                          ? 'Download or import a model, then choose Use model. Inference runs in this browser with WebGPU.'
                          : 'Download or import a model, then choose Use model. Inference runs on your device.'),
                  style: TextStyle(color: colors.onSurfaceVariant),
                ),
              const SizedBox(height: 16),
              for (final item in models.models)
                _ModelRow(
                  model: item,
                  selected: item == model,
                  active: models.preference?.model == item,
                  installed: models.isModelReady(item),
                  partial: models.hasPartial(item),
                  task: models.transfer(item),
                  onTap: () {
                    if (_working || item == model) return;
                    setState(() {
                      _error = null;
                      _choice = item == models.preference?.model
                          ? models.preference!
                          : ModelPreference.defaults(item);
                    });
                  },
                ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: SelectableText(
                    error,
                    style: TextStyle(color: colors.error),
                  ),
                ),
              if (task != null)
                Text(
                  'You can close this window while the transfer continues.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                )
              else if (models.supportsManagement && models.available) ...[
                if (!ready)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Text(
                      'File · ${model.fileName}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.outline,
                      ),
                    ),
                  ),
                if (model.backends.length > 1 ||
                    model.visionBackends.isNotEmpty ||
                    model.audioBackends.isNotEmpty)
                  ExpansionTile(
                    key: ValueKey(model.id),
                    title: const Text('Hardware settings'),
                    subtitle: Text(
                      [
                        _choice.backend.name.toUpperCase(),
                        if (_choice.visionBackend != null) 'Vision',
                        if (_choice.audioBackend != null) 'Audio',
                      ].join(' · '),
                    ),
                    tilePadding: EdgeInsets.zero,
                    shape: const Border(),
                    collapsedShape: const Border(),
                    children: [
                      _backend(
                        'Text',
                        model.backends,
                        _choice.backend,
                        (b) => ModelPreference(
                          model: model,
                          backend: b!,
                          visionBackend: _choice.visionBackend,
                          audioBackend: _choice.audioBackend,
                        ),
                      ),
                      _backend(
                        'Vision',
                        model.visionBackends,
                        _choice.visionBackend,
                        (b) => ModelPreference(
                          model: model,
                          backend: _choice.backend,
                          visionBackend: b,
                          audioBackend: _choice.audioBackend,
                        ),
                        optional: true,
                      ),
                      _backend(
                        'Audio',
                        model.audioBackends,
                        _choice.audioBackend,
                        (b) => ModelPreference(
                          model: model,
                          backend: _choice.backend,
                          visionBackend: _choice.visionBackend,
                          audioBackend: b,
                        ),
                        optional: true,
                      ),
                    ],
                  ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _backend(
    String label,
    List<Processor> names,
    Processor? selected,
    ModelPreference Function(Processor?) update, {
    bool optional = false,
  }) {
    if (names.isEmpty) return const SizedBox.shrink();
    return Row(
      children: [
        SizedBox(width: 70, child: Text(label)),
        Expanded(
          child: Wrap(
            spacing: 6,
            children: [
              for (final backend in [if (optional) null, ...names])
                ChoiceChip(
                  label: Text(backend?.name.toUpperCase() ?? 'Off'),
                  selected: backend == selected,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => _choice = update(backend)),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ModelRow extends StatelessWidget {
  const _ModelRow({
    required this.model,
    required this.selected,
    required this.active,
    required this.installed,
    required this.partial,
    required this.task,
    required this.onTap,
  });
  final ModelInfo model;
  final bool selected;
  final bool active;
  final bool installed;
  final bool partial;
  final ModelTransfer? task;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final transfer = task;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: selected
            ? colors.primaryContainer.withValues(alpha: 0.6)
            : colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: selected ? colors.primary : colors.outlineVariant,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 14),
            child: Row(
              children: [
                Icon(
                  selected ? LucideIcons.circleDot : LucideIcons.circle,
                  color: selected ? colors.primary : colors.outline,
                  size: 18,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(model.name, style: theme.textTheme.labelLarge),
                      const SizedBox(height: 4),
                      Text(
                        [
                          if (model.size.isNotEmpty) model.size,
                          'Text',
                          if (model.visionBackends.isNotEmpty) 'Images',
                          if (model.audioBackends.isNotEmpty) 'Voice',
                          if (active)
                            'Selected'
                          else if (installed)
                            'Installed'
                          else if (partial && task == null)
                            'Paused',
                        ].join(' · '),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      if (transfer != null)
                        ListenableBuilder(
                          listenable: transfer,
                          builder: (_, _) => Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Row(
                              children: [
                                Expanded(
                                  child: LinearProgressIndicator(
                                    value: transfer.progress,
                                  ),
                                ),
                                if (transfer.progress case final progress?) ...[
                                  const SizedBox(width: 10),
                                  Text(switch (transfer.phase) {
                                    TransferPhase.verifying =>
                                      'Verifying ${(progress * 100).floor()}%',
                                    TransferPhase.saving => 'Saving…',
                                    TransferPhase.transferring =>
                                      '${(progress * 100).floor()}%',
                                  }),
                                ],
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (installed)
                  Icon(
                    LucideIcons.circleCheck,
                    color: colors.primary,
                    size: 19,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
