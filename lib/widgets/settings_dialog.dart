import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../model/appearance.dart';
import '../application/user_settings.dart';
import 'dialogs.dart';
import 'theme.dart';

class SettingsDialog extends StatefulWidget {
  const SettingsDialog({super.key, required this.preferences});
  final UserSettings preferences;

  @override
  State<SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends State<SettingsDialog> {
  late AppearanceMode _mode = widget.preferences.theme;
  late Color _accent = widget.preferences.accent;
  late bool _custom = !accentChoices.containsValue(_accent);
  late final _hex = TextEditingController(text: hexColor(_accent));
  bool _invalidColor = false;
  late int? _tokens = widget.preferences.maxTokens;
  late bool _sendOnEnter = widget.preferences.sendOnEnter;
  late final _instruction = TextEditingController(
    text: widget.preferences.instruction,
  );
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _hex.dispose();
    _instruction.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await widget.preferences.save(
        theme: _mode,
        accent: _accent,
        instruction: _instruction.text,
        maxTokens: _tokens,
        sendOnEnter: _sendOnEnter,
      );
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = 'Could not save settings. $error';
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final brightness = switch (_mode) {
      AppearanceMode.light => Brightness.light,
      AppearanceMode.dark => Brightness.dark,
      AppearanceMode.system => MediaQuery.platformBrightnessOf(context),
    };
    // Preview both choices here. Dismissing the dialog discards the draft.
    return AnimatedTheme(
      data: appTheme(brightness, accent: _accent),
      duration: const Duration(milliseconds: 160),
      child: Builder(builder: _content),
    );
  }

  Widget _content(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return AppDialog(
      title: 'Settings',
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving || _invalidColor ? null : _save,
          child: const Text('Save changes'),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Appearance', style: theme.textTheme.titleMedium),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final (mode, icon, label) in const [
                (AppearanceMode.system, LucideIcons.monitor, 'System'),
                (AppearanceMode.light, LucideIcons.sun, 'Light'),
                (AppearanceMode.dark, LucideIcons.moon, 'Dark'),
              ])
                ChoiceChip(
                  avatar: Icon(icon, size: 16),
                  label: Text(label),
                  showCheckmark: false,
                  selected: _mode == mode,
                  onSelected: (_) => setState(() => _mode = mode),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('Accent color', style: theme.textTheme.titleSmall),
              Text(
                _custom
                    ? 'Custom'
                    : accentChoices.entries
                          .firstWhere((entry) => entry.value == _accent)
                          .key,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 2,
            children: [
              for (final choice in accentChoices.entries)
                _Swatch(
                  label: choice.key,
                  color: choice.value,
                  selected: !_custom && _accent == choice.value,
                  onPressed: () => setState(() {
                    _accent = choice.value;
                    _custom = _invalidColor = false;
                  }),
                ),
              _Swatch(
                label: 'Custom color',
                color: _custom ? _accent : null,
                selected: _custom,
                onPressed: () => setState(() {
                  if (!_custom) _hex.text = hexColor(_accent);
                  _custom = true;
                }),
              ),
            ],
          ),
          if (_custom)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: TextField(
                controller: _hex,
                autocorrect: false,
                enableSuggestions: false,
                style: const TextStyle(fontFamily: 'DM Mono'),
                decoration: InputDecoration(
                  labelText: 'Hex color',
                  hintText: '3B6C62',
                  errorText: _invalidColor ? 'Enter six hex digits.' : null,
                ),
                onChanged: (value) => setState(() {
                  final color = parseAccent(value);
                  _invalidColor = color == null;
                  if (color != null) _accent = color;
                }),
              ),
            ),
          const SizedBox(height: 18),
          const Divider(),
          const SizedBox(height: 14),
          Text('Chat', style: theme.textTheme.titleMedium),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Send with Enter'),
            subtitle: const Text(
              'Shift + Enter adds a line. Ctrl + Enter or Cmd + Enter always sends.',
            ),
            value: _sendOnEnter,
            onChanged: (value) => setState(() => _sendOnEnter = value),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<int>(
            initialValue: _tokens ?? 0,
            decoration: const InputDecoration(labelText: 'Response limit'),
            isExpanded: true,
            items: [
              for (final count in const [0, ...UserSettings.tokenLimits])
                DropdownMenuItem(
                  value: count,
                  child: Text(count == 0 ? 'Model default' : '$count tokens'),
                ),
            ],
            onChanged: (value) =>
                setState(() => _tokens = value == 0 ? null : value),
          ),
          const SizedBox(height: 22),
          TextField(
            controller: _instruction,
            minLines: 3,
            maxLines: 6,
            style: theme.textTheme.bodyMedium,
            decoration: const InputDecoration(
              labelText: 'Custom instructions',
              alignLabelWithHint: true,
              floatingLabelBehavior: FloatingLabelBehavior.always,
              hintText: 'For example, keep replies brief and include working examples.',
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Applies to future responses in all chats on this device.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          if (_error != null)
            Text(_error!, style: TextStyle(color: colors.error)),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.label,
    required this.color,
    required this.selected,
    required this.onPressed,
  });

  final String label;
  final Color? color;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final fill = color ?? colors.surfaceContainer;
    return Semantics(
      selected: selected,
      child: IconButton(
        tooltip: label,
        onPressed: onPressed,
        style: IconButton.styleFrom(
          fixedSize: const Size.square(44),
          padding: EdgeInsets.zero,
          visualDensity: VisualDensity.standard,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: const CircleBorder(),
        ),
        icon: Container(
          width: 36,
          height: 36,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              width: 2,
              color: selected ? colors.primary : Colors.transparent,
            ),
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: fill,
              border: Border.all(
                color: colors.onSurface.withValues(alpha: .18),
              ),
            ),
            child: selected
                ? Icon(
                    LucideIcons.check,
                    size: 17,
                    color: fill.computeLuminance() > .179
                        ? Colors.black
                        : Colors.white,
                  )
                : color == null
                ? Icon(LucideIcons.pipette, size: 15, color: colors.onSurface)
                : null,
          ),
        ),
      ),
    );
  }
}
