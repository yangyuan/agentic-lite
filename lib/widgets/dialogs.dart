import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

class AppDialog extends StatelessWidget {
  const AppDialog({
    super.key,
    required this.title,
    required this.child,
    required this.actions,
  });
  final String title;
  final Widget child;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final narrow = MediaQuery.sizeOf(context).width < 520;
    final pad = narrow ? 16.0 : 24.0;
    final heading = Padding(
      padding: EdgeInsets.fromLTRB(pad, 12, 10, 12),
      child: Row(
        children: [
          Expanded(child: Text(title, style: theme.textTheme.titleLarge)),
          IconButton(
            tooltip: 'Close',
            onPressed: () => Navigator.pop(context),
            icon: const Icon(LucideIcons.x),
          ),
        ],
      ),
    );
    final body = Padding(
      padding: EdgeInsets.symmetric(horizontal: pad),
      child: child,
    );
    final footer = Padding(
      padding: EdgeInsets.symmetric(horizontal: pad, vertical: 14),
      child: OverflowBar(
        spacing: 10,
        overflowSpacing: 6,
        alignment: MainAxisAlignment.end,
        children: actions,
      ),
    );
    return Dialog(
      insetPadding: EdgeInsets.all(narrow ? 10 : 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540, maxHeight: 780),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final short = constraints.maxHeight < 350;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!short) heading,
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [if (short) heading, body, if (short) footer],
                    ),
                  ),
                ),
                if (!short) footer,
              ],
            );
          },
        ),
      ),
    );
  }
}

Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String detail,
  required String action,
}) async {
  return await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(detail),
          scrollable: true,
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
                foregroundColor: Theme.of(context).colorScheme.onError,
              ),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;
}

Future<String?> renameChat(BuildContext context, String title) async {
  var value = title;
  return showDialog<String>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, rebuild) {
        void submit() {
          if (value.trim().isNotEmpty) Navigator.pop(context, value.trim());
        }

        return AppDialog(
          title: 'Rename chat',
          actions: [
            FilledButton(
              onPressed: value.trim().isEmpty ? null : submit,
              child: const Text('Save'),
            ),
          ],
          child: TextFormField(
            initialValue: title,
            autofocus: true,
            maxLength: 100,
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => submit(),
            onChanged: (text) => rebuild(() => value = text),
            decoration: const InputDecoration(labelText: 'Chat title'),
          ),
        );
      },
    ),
  );
}
