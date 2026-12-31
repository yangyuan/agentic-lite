import 'package:flutter/foundation.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../application/chat_index.dart';
import 'theme.dart';

enum ChatAction { rename, pin, copy, delete }

typedef ChatActionCallback = void Function(ChatSummary, ChatAction);

class ChatNavigation extends StatelessWidget {
  const ChatNavigation({
    super.key,
    required this.history,
    required this.chatId,
    required this.rail,
    required this.drawer,
    required this.onSelect,
    required this.onToggle,
    required this.onSearch,
    required this.onModels,
    required this.onSettings,
    required this.onAction,
    required this.downloading,
  });

  final ChatIndex history;
  final String? chatId;
  final bool rail;
  final bool drawer;
  final bool downloading;
  final ValueChanged<String?> onSelect;
  final VoidCallback onToggle;
  final VoidCallback onSearch;
  final VoidCallback onModels;
  final VoidCallback onSettings;
  final ChatActionCallback onAction;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) =>
        _panel(context, small: bounds.maxHeight < 480),
  );

  Widget _panel(BuildContext context, {required bool small}) {
    final colors = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    final mac = defaultTargetPlatform == TargetPlatform.macOS;
    final chats = history.chats;

    Widget action(
      IconData icon,
      String label,
      VoidCallback onPressed, {
      String? shortcut,
      bool filled = false,
      bool dot = false,
    }) {
      final glyph = Badge(
        isLabelVisible: dot,
        backgroundColor: colors.primary,
        child: Icon(icon, size: 18),
      );
      if (rail) {
        final style = IconButton.styleFrom(
          backgroundColor: filled ? colors.primary : null,
          foregroundColor: filled ? colors.onPrimary : colors.onSurfaceVariant,
          minimumSize: const Size.square(44),
        );
        return IconButton(
          tooltip: label,
          icon: glyph,
          onPressed: onPressed,
          style: style,
        );
      }
      final child = Row(
        children: [
          glyph,
          const SizedBox(width: 12),
          Expanded(
            child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          if (shortcut != null &&
              !drawer &&
              MediaQuery.textScalerOf(context).scale(12) <= 14)
            Text(
              shortcut,
              style: TextStyle(
                color: filled
                    ? colors.onPrimary.withValues(alpha: .84)
                    : colors.outline,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
        ],
      );
      final style = TextButton.styleFrom(
        foregroundColor: filled ? colors.onPrimary : colors.onSurfaceVariant,
        backgroundColor: filled ? colors.primary : null,
        minimumSize: const Size(0, 44),
        visualDensity: VisualDensity.standard,
        padding: const EdgeInsets.symmetric(horizontal: 14),
      );
      return TextButton(onPressed: onPressed, style: style, child: child);
    }

    final items = <Object>[];
    for (final entry in chats) {
      if (items.isEmpty || (items.last as ChatSummary).pinned != entry.pinned) {
        items.add(entry.pinned ? 'Pinned' : 'Recent');
      }
      items.add(entry);
    }

    Widget section(String label) => Padding(
      padding: const EdgeInsets.fromLTRB(14, 15, 12, 8),
      child: Text(
        label,
        style: theme.textTheme.labelMedium?.copyWith(
          color: colors.outline,
          fontWeight: FontWeight.w600,
          fontSize: 13,
        ),
      ),
    );

    final panel = Column(
      crossAxisAlignment: rail
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: small ? 54 : 74,
          child: rail
              ? IconButton(
                  tooltip: 'Open sidebar',
                  onPressed: onToggle,
                  icon: const BrandMark(size: 30),
                )
              : Row(
                  children: [
                    const SizedBox(width: 9),
                    const BrandMark(size: 31),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Agentic Lite',
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontSize: 19,
                          letterSpacing: -0.7,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: drawer ? 'Close sidebar' : 'Collapse sidebar',
                      icon: Icon(
                        drawer ? LucideIcons.x : LucideIcons.panelLeftClose,
                        size: 18,
                      ),
                      onPressed: onToggle,
                    ),
                  ],
                ),
        ),
        if (!small) const SizedBox(height: 7),
        action(
          LucideIcons.squarePen,
          'New chat',
          () => onSelect(null),
          filled: true,
          shortcut: mac ? 'Cmd Shift O' : 'Ctrl Shift O',
        ),
        const SizedBox(height: 6),
        action(
          LucideIcons.search,
          'Search chats',
          onSearch,
          shortcut: mac ? 'Cmd K' : 'Ctrl K',
        ),
        action(LucideIcons.boxes, 'Models', onModels, dot: downloading),
        if (rail) action(LucideIcons.history, 'Chat history', onToggle),
        if (!rail) ...[
          const Padding(
            padding: EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: Divider(),
          ),
          if (items.isEmpty) ...[
            section('Recent'),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 4),
              child: Text(
                history.loading
                    ? 'Loading saved chats…'
                    : 'Your chats will appear here.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.outline,
                  fontSize: 13,
                ),
              ),
            ),
          ],
        ],
        if (small && !rail)
          for (final item in items)
            item is ChatSummary
                ? _entry(context, item)
                : section(item as String)
        else if (!small)
          Expanded(
            child: rail
                ? const SizedBox.shrink()
                : ListView.builder(
                    padding: const EdgeInsets.only(bottom: 12),
                    itemCount: items.length,
                    itemBuilder: (_, index) {
                      final item = items[index];
                      return item is ChatSummary
                          ? _entry(context, item)
                          : section(item as String);
                    },
                  ),
          ),
        const Padding(
          padding: EdgeInsets.fromLTRB(10, 8, 10, 8),
          child: Divider(),
        ),
        action(LucideIcons.settings2, 'Settings', onSettings),
        const SizedBox(height: 12),
      ],
    );

    return Material(
      color: colors.surfaceContainerLow,
      child: Container(
        width: rail ? 76 : 270,
        decoration: BoxDecoration(
          border: Border(right: BorderSide(color: colors.outlineVariant)),
        ),
        padding: EdgeInsets.symmetric(horizontal: rail ? 8 : 15),
        child: SafeArea(
          child: small ? SingleChildScrollView(child: panel) : panel,
        ),
      ),
    );
  }

  Widget _entry(BuildContext context, ChatSummary chat) {
    final theme = Theme.of(context);
    final selected = chat.id == chatId;
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Material(
        color: selected ? colors.primaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(11),
        child: InkWell(
          borderRadius: BorderRadius.circular(11),
          onTap: () => onSelect(chat.id),
          child: Padding(
            padding: const EdgeInsets.only(left: 14),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    chat.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: selected
                          ? colors.onPrimaryContainer
                          : colors.onSurface,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                ),
                if (history.isUnsaved(chat.id))
                  Icon(LucideIcons.circleAlert, color: colors.error, size: 15),
                ChatMenu(chat: chat, onAction: onAction),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ChatMenu extends StatelessWidget {
  const ChatMenu({super.key, required this.chat, required this.onAction});
  final ChatSummary chat;
  final ChatActionCallback onAction;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    PopupMenuItem<ChatAction> item(
      ChatAction action,
      IconData icon,
      String label,
    ) {
      final color = action == ChatAction.delete
          ? colors.error
          : colors.onSurface;
      return PopupMenuItem(
        value: action,
        child: Row(
          children: [
            Icon(icon, size: 17, color: color),
            const SizedBox(width: 12),
            Text(label, style: TextStyle(color: color)),
          ],
        ),
      );
    }

    return PopupMenuButton<ChatAction>(
      tooltip: 'Chat options',
      icon: const Icon(LucideIcons.ellipsis, size: 18),
      onSelected: (action) => onAction(chat, action),
      itemBuilder: (_) => [
        item(
          ChatAction.pin,
          chat.pinned ? LucideIcons.pinOff : LucideIcons.pin,
          chat.pinned ? 'Unpin' : 'Pin',
        ),
        item(ChatAction.rename, LucideIcons.pencil, 'Rename'),
        item(ChatAction.copy, LucideIcons.copy, 'Copy chat'),
        item(ChatAction.delete, LucideIcons.trash2, 'Delete'),
      ],
    );
  }
}

class SearchChats extends StatefulWidget {
  const SearchChats({super.key, required this.chats});
  final List<ChatSummary> chats;

  @override
  State<SearchChats> createState() => _SearchChatsState();
}

class _SearchChatsState extends State<SearchChats> {
  // A request made before attachment takes effect as the field joins the
  // focus tree, without waiting for autofocus after layout.
  final _field = FocusNode(debugLabel: 'Chat search')..requestFocus();
  String _query = '';

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final results = widget.chats
        .where((entry) => entry.matches(_query))
        .toList();
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520, maxHeight: 500),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: TextField(
                focusNode: _field,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) {
                  if (results.isNotEmpty) {
                    Navigator.pop(context, results.first.id);
                  }
                },
                onChanged: (value) => setState(() => _query = value),
                decoration: InputDecoration(
                  hintText: 'Search titles and messages',
                  prefixIcon: const Icon(LucideIcons.search, size: 19),
                  suffixIcon: IconButton(
                    tooltip: 'Close search',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(LucideIcons.x),
                  ),
                ),
              ),
            ),
            Expanded(
              child: results.isEmpty
                  ? Center(
                      child: Text(
                        widget.chats.isEmpty
                            ? 'No saved chats yet'
                            : 'No matches',
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
                      itemCount: results.length,
                      itemBuilder: (_, index) {
                        final entry = results[index];
                        return ListTile(
                          leading: Icon(
                            entry.pinned
                                ? LucideIcons.pin
                                : LucideIcons.messageSquare,
                            size: 18,
                          ),
                          title: Text(
                            entry.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            entry.excerpt(_query) ??
                                MaterialLocalizations.of(context)
                                    .formatMediumDate(entry.updated.toLocal()),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () => Navigator.pop(context, entry.id),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
