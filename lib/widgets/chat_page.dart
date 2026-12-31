import 'dart:async';

import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../application/chat_index.dart';
import '../application/chat_session.dart';
import '../application/composer.dart';
import '../model/appearance.dart';
import 'chat/composer.dart';
import 'chat/transcript.dart';
import 'chat/welcome.dart';
import 'dialogs.dart';
import 'models_dialog.dart';
import 'navigation.dart';
import 'settings_dialog.dart';
import 'theme.dart';

class ChatPage extends StatefulWidget {
  const ChatPage({
    super.key,
    required this.agent,
    required this.composer,
    required this.onPreviewAppearance,
  });
  final ChatSession agent;
  final Composer composer;
  final ValueChanged<Appearance?> onPreviewAppearance;
  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final _scaffold = GlobalKey<ScaffoldState>();
  final _composer = GlobalKey();
  final _text = TextEditingController();
  final _focus = FocusNode();
  Composer get _compose => widget.composer;
  final _drafts = <String?, (TextEditingValue, List<PhotoAttachment>)>{};
  bool _collapsed = false;

  ChatSession get agent => widget.agent;

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  bool _canChange() {
    _scaffold.currentState?.closeDrawer();
    if (_compose.processing) {
      notice(context, 'Finish adding your attachment first.');
      return false;
    }
    if (_compose.recording) {
      notice(context, 'Send or cancel your recording first.');
      return false;
    }
    if (agent.busy) {
      notice(
        context,
        agent.generating ? 'Stop the response first.' : 'The model is loading.',
      );
      return false;
    }
    return true;
  }

  Future<void> _select(String? id) async {
    if (!_canChange()) return;
    if (!agent.temporary && agent.chatId == id) {
      _focus.requestFocus();
      return;
    }
    if (agent.temporary &&
        (agent.messages.isNotEmpty ||
            _text.text.isNotEmpty ||
            _compose.photoAttachments.isNotEmpty) &&
        !await confirm(
          context,
          title: 'Leave temporary chat?',
          detail: 'The messages in this chat will disappear when you leave.',
          action: 'Leave',
        )) {
      return;
    }
    if (!mounted) return;
    final current = agent.chatId;
    final keepDraft = !agent.temporary;
    await agent.openChat(
      id,
      onOpened: () {
        if (!mounted) return;
        if (keepDraft &&
            (_text.text.isNotEmpty || _compose.photoAttachments.isNotEmpty)) {
          _drafts[current] = (
            _text.value.copyWith(composing: TextRange.empty),
            _compose.photoAttachments,
          );
        }
        _restoreDraft(id);
      },
    );
  }

  void _restoreDraft(String? id) {
    if (!mounted) return;
    final draft = _drafts.remove(id);
    _text.value = draft?.$1 ?? TextEditingValue.empty;
    _compose.replacePhotos(draft?.$2 ?? const []);
    if (MediaQuery.sizeOf(context).width >= 720) _focus.requestFocus();
  }

  Future<void> _action(ChatSummary entry, ChatAction action) async {
    if (!_canChange()) return;
    final history = agent.history;
    try {
      switch (action) {
        case ChatAction.pin:
          await history.update(entry.id, pinned: !entry.pinned);
        case ChatAction.rename:
          final title = await renameChat(context, entry.title);
          if (title != null) await history.update(entry.id, title: title);
        case ChatAction.copy:
          final transcript = await history.markdown(entry);
          if (mounted) await copyText(context, transcript);
        case ChatAction.delete:
          if (!await confirm(
            context,
            title: 'Delete chat?',
            detail:
                '“${entry.title}” will be removed from this device. This can’t be undone.',
            action: 'Delete',
          )) {
            return;
          }
          await agent.deleteChat(entry.id, onClosed: () => _restoreDraft(null));
          _drafts.remove(entry.id);
      }
    } catch (error) {
      if (mounted) notice(context, 'Could not update this chat. $error');
    }
  }

  Future<T?> _showPanel<T>(WidgetBuilder builder) async {
    // Disconnect the editor before the dialog's first frame. Otherwise fast
    // typing after a keyboard shortcut can modify the draft underneath it.
    final editing = _focus.hasFocus;
    if (editing) _focus.unfocus();
    try {
      return await showDialog<T>(context: context, builder: builder);
    } finally {
      if (editing && mounted) _focus.requestFocus();
    }
  }

  Future<void> _search() async {
    if (!_canChange()) return;
    final id = await _showPanel<String>(
      (_) => SearchChats(chats: agent.history.chats),
    );
    if (id != null && mounted) await _select(id);
  }

  Future<void> _settings() async {
    _scaffold.currentState?.closeDrawer();
    if (agent.preferences.loading) {
      notice(context, 'Restoring your settings…');
      return;
    }
    try {
      await _showPanel<void>(
        (_) => SettingsDialog(
          preferences: agent.preferences,
          onPreview: widget.onPreviewAppearance,
        ),
      );
    } finally {
      if (mounted) widget.onPreviewAppearance(null);
    }
  }

  void _models() {
    if (!_canChange()) return;
    unawaited(_showPanel<void>((_) => ModelsDialog(agent: agent)));
  }

  void _insert(String prompt) {
    final next = _text.text.isEmpty ? prompt : '$prompt\n\n${_text.text}';
    _text.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        for (final mac in [false, true]) ...{
          SingleActivator(LogicalKeyboardKey.keyK, control: !mac, meta: mac):
              _search,
          SingleActivator(
            LogicalKeyboardKey.keyO,
            control: !mac,
            meta: mac,
            shift: true,
          ): () =>
              _select(null),
          SingleActivator(LogicalKeyboardKey.comma, control: !mac, meta: mac):
              _settings,
        },
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (_scaffold.currentState?.isDrawerOpen == true) {
            _scaffold.currentState?.closeDrawer();
          } else if (agent.generating) {
            agent.stop();
          } else {
            _focus.unfocus();
          }
        },
      },
      // If focus leaves the composer or a transient button disappears, keep
      // keyboard shortcuts in this route's workspace. Dialogs have their own scope.
      child: FocusScope(
        autofocus: true,
        skipTraversal: true,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final mobile = constraints.maxWidth < 720;
            final tablet = !mobile && constraints.maxWidth < 1024;
            final rail = tablet || _collapsed;
            void toggle() {
              if (mobile || tablet) {
                _scaffold.currentState?.openDrawer();
              } else {
                setState(() => _collapsed = !_collapsed);
              }
            }

            return ListenableBuilder(
              listenable: Listenable.merge([
                agent,
                agent.models,
                agent.history,
              ]),
              builder: (context, _) {
                Widget navigation({bool drawer = false}) => ChatNavigation(
                  history: agent.history,
                  chatId: agent.chatId,
                  rail: rail && !drawer,
                  drawer: drawer,
                  downloading: agent.models.activeTransfer != null,
                  onSelect: _select,
                  onToggle: drawer
                      ? () => _scaffold.currentState?.closeDrawer()
                      : toggle,
                  onSearch: _search,
                  onModels: _models,
                  onSettings: _settings,
                  onAction: _action,
                );
                return Scaffold(
                  key: _scaffold,
                  drawer: mobile || tablet
                      ? Drawer(
                          width: 292,
                          shape: const RoundedRectangleBorder(),
                          child: navigation(drawer: true),
                        )
                      : null,
                  body: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!mobile) navigation(),
                      Expanded(
                        key: const ValueKey('workspace'),
                        child: SafeArea(
                          child: LayoutBuilder(
                            builder: (context, bounds) {
                              final height = bounds.maxHeight;
                              return Column(
                                children: [
                                  if (height > 240)
                                    _header(mobile: mobile, onMenu: toggle),
                                  Expanded(child: _content(mobile, height)),
                                  if (height > 450) _footer(mobile),
                                ],
                              );
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }

  Widget _header({required bool mobile, required VoidCallback onMenu}) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final current = agent.history.byId(agent.chatId);
    final empty = agent.messages.isEmpty;
    return SizedBox(
      height: mobile ? 58 : 72,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: mobile ? 8 : 24),
        child: Row(
          children: [
            if (mobile) ...[
              IconButton(
                tooltip: 'Open sidebar',
                icon: const Icon(LucideIcons.menu, size: 21),
                onPressed: onMenu,
              ),
              const SizedBox(width: 4),
            ],
            Expanded(
              child: Row(
                children: [
                  if (mobile && empty && !agent.temporary) ...[
                    const BrandMark(size: 26),
                    const SizedBox(width: 8),
                  ],
                  Flexible(
                    child: Text(
                      current?.title ??
                          (agent.temporary
                              ? 'Temporary chat'
                              : !empty
                              ? agent.messages.first.title
                              : mobile
                              ? 'Agentic Lite'
                              : 'New chat'),
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: empty && !mobile
                            ? colors.onSurfaceVariant
                            : colors.onSurface,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (current != null)
                    ChatMenu(chat: current, onAction: _action),
                ],
              ),
            ),
            if (empty) ...[
              if (mobile)
                IconButton(
                  tooltip: agent.temporary
                      ? 'Save future chats'
                      : 'Temporary chat',
                  color: agent.temporary
                      ? colors.primary
                      : colors.onSurfaceVariant,
                  onPressed: agent.toggleTemporary,
                  icon: const Icon(LucideIcons.messageCircleDashed),
                )
              else
                Tooltip(
                  message: 'Leave this chat out of local history',
                  child: TextButton.icon(
                    icon: const Icon(LucideIcons.messageCircleDashed, size: 18),
                    label: Text(agent.temporary ? 'Temporary on' : 'Temporary'),
                    onPressed: agent.toggleTemporary,
                    style: TextButton.styleFrom(
                      foregroundColor: agent.temporary
                          ? colors.primary
                          : colors.onSurfaceVariant,
                      backgroundColor: agent.temporary
                          ? colors.primaryContainer
                          : null,
                    ),
                  ),
                ),
            ],
            IconButton(
              tooltip: dark ? 'Use light theme' : 'Use dark theme',
              icon: Icon(dark ? LucideIcons.sun : LucideIcons.moon),
              onPressed: agent.preferences.loading
                  ? null
                  : () async {
                      try {
                        await agent.preferences.setTheme(
                          dark ? AppearanceMode.light : AppearanceMode.dark,
                        );
                      } catch (_) {
                        if (mounted) notice(context, 'Could not save theme.');
                      }
                    },
            ),
            if (mobile)
              IconButton(
                tooltip: 'New chat',
                onPressed: () => _select(null),
                icon: const Icon(LucideIcons.squarePen),
              ),
          ],
        ),
      ),
    );
  }

  Widget _content(bool mobile, double height) {
    final compact = height < 480;
    final empty = agent.messages.isEmpty;
    final error = agent.error ?? agent.history.warning;
    final save = agent.history.status(agent.chatId);
    final composer = ChatBox(
      key: _composer,
      agent: agent,
      compose: _compose,
      controller: _text,
      focus: _focus,
      onChooseModel: _models,
      compact: compact,
    );
    Widget centered(Widget child) => Padding(
      padding: EdgeInsets.symmetric(horizontal: mobile ? 14 : 28),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: maxChatWidth),
          child: child,
        ),
      ),
    );

    final input = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (save == SaveState.conflict || save == SaveState.failed)
          _Notice(
            text: save == SaveState.conflict
                ? 'This chat changed in another window. Save your version separately.'
                : 'Unsaved changes. Keep this window open and check the available space.',
            retryLabel: save == SaveState.conflict
                ? 'Save a copy'
                : 'Retry save',
            onRetry: agent.busy ? null : agent.recoverSave,
          ),
        if (error != null)
          _Notice(
            text: error,
            onDismiss: agent.error == null
                ? agent.history.dismissWarning
                : agent.dismissError,
            onRetry: agent.error != null && agent.canReload
                ? agent.retryInitialization
                : null,
          ),
        composer,
      ],
    );

    if (empty) {
      return LayoutBuilder(
        builder: (context, box) {
          return SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight),
              child: centered(
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (height >= 310)
                      Welcome(
                        compact: height < 590,
                        temporary: agent.temporary,
                      ),
                    input,
                    if (!compact && !agent.temporary) ...[
                      const SizedBox(height: 17),
                      Starters(onSelected: _insert),
                    ],
                    SizedBox(height: compact ? 8 : 42),
                  ],
                ),
              ),
            ),
          );
        },
      );
    }
    return Column(
      children: [
        Expanded(
          child: Transcript(
            key: ValueKey(agent.chatId),
            messages: agent.messages,
            streaming: agent.generating ? agent.streaming : null,
            onRetry: agent.state == AgentState.standby ? agent.retry : null,
            mobile: mobile,
            onReuse: _insert,
          ),
        ),
        ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight:
                (height - (height > 240 ? 72 : 0) - (height > 450 ? 48 : 0))
                    .clamp(0, double.infinity),
          ),
          child: SingleChildScrollView(
            child: Padding(
              padding: EdgeInsets.only(top: 6, bottom: compact ? 4 : 0),
              child: centered(input),
            ),
          ),
        ),
      ],
    );
  }

  Widget _footer(bool mobile) {
    final colors = Theme.of(context).colorScheme;
    final transfer = agent.models.lastTransfer;
    final save = agent.history.status(agent.chatId);
    final message = switch (agent.state) {
      _ when save == SaveState.failed || save == SaveState.conflict =>
        'Unsaved changes in this window',
      _ when save == SaveState.saving => 'Saving chat…',
      AgentState.restoring => 'Checking device and saved models…',
      AgentState.changingChat => 'Updating chat…',
      AgentState.preparing => 'Preparing model…',
      AgentState.stopping => 'Stopping response…',
      _ when agent.models.readOnlyNotice != null =>
        agent.models.readOnlyNotice!,
      _ when !agent.models.available =>
        'WebGPU unavailable · View requirements',
      _ when transfer != null && agent.models.error(transfer) != null =>
        'Model transfer failed · View details',
      _ when transfer != null && agent.models.isModelReady(transfer) =>
        '${transfer.name} is ready · Set up',
      _ when agent.temporary => 'This chat won’t be saved',
      _ when agent.state == AgentState.init =>
        'Choose a model to chat on this device',
      _ => 'Chats are saved on this device',
    };
    return SizedBox(
      height: mobile ? 42 : 48,
      child: TextButton.icon(
        onPressed: agent.busy || save == SaveState.saving
            ? null
            : save == SaveState.failed || save == SaveState.conflict
            ? agent.recoverSave
            : _models,
        style: TextButton.styleFrom(
          foregroundColor: colors.outline,
          textStyle: Theme.of(context).textTheme.bodySmall,
        ),
        icon: Icon(
          save == SaveState.failed ||
                  save == SaveState.conflict ||
                  !agent.models.available ||
                  (transfer != null && agent.models.error(transfer) != null)
              ? LucideIcons.circleAlert
              : transfer != null && agent.models.isModelReady(transfer)
              ? LucideIcons.circleCheck
              : LucideIcons.shieldCheck,
          size: 14,
        ),
        label: Text(message, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({
    required this.text,
    this.onDismiss,
    this.onRetry,
    this.retryLabel = 'Retry',
  });
  final String text;
  final VoidCallback? onDismiss;
  final VoidCallback? onRetry;
  final String retryLabel;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.only(left: 12),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: colors.errorContainer.withValues(alpha: .55),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Tooltip(
              message: text,
              child: Text(
                text,
                style: TextStyle(color: colors.onErrorContainer),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          if (onRetry != null)
            TextButton(onPressed: onRetry, child: Text(retryLabel)),
          if (onDismiss != null)
            IconButton(
              tooltip: 'Dismiss',
              onPressed: onDismiss,
              icon: const Icon(LucideIcons.x, size: 16),
            ),
        ],
      ),
    );
  }
}
