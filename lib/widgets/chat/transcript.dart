import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../application/chat_session.dart';
import '../../model/chat_message.dart';
import '../theme.dart';
import 'message.dart';

class Transcript extends StatefulWidget {
  const Transcript({
    super.key,
    required this.agent,
    required this.mobile,
    required this.onReuse,
  });
  final ChatSession agent;
  final bool mobile;
  final ValueChanged<String> onReuse;

  @override
  State<Transcript> createState() => _TranscriptState();
}

class _TranscriptState extends State<Transcript> {
  final _scroll = ScrollController();
  final _following = ValueNotifier(true);
  bool _scheduled = false;
  ChatMessage? _lastPrompt;

  @override
  void dispose() {
    _scroll.dispose();
    _following.dispose();
    super.dispose();
  }

  void _follow() {
    if (_scheduled || !_following.value) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!mounted || !_scroll.hasClients || !_following.value) return;
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  @override
  Widget build(BuildContext context) {
    final agent = widget.agent;
    final messages = agent.messages;
    final prompt = messages.reversed
        .where((message) => message.author == Author.user)
        .firstOrNull;
    if (prompt != _lastPrompt) {
      _following.value = true;
      _lastPrompt = prompt;
    }
    _follow();
    final pending =
        agent.generating && messages.last.author != Author.assistant;
    return Stack(
      children: [
        NotificationListener<ScrollMetricsNotification>(
          onNotification: (event) {
            if (event.depth == 0) _follow();
            return false;
          },
          child: NotificationListener<ScrollUpdateNotification>(
            onNotification: (event) {
              if (event.depth == 0 && (event.scrollDelta ?? 0) != 0) {
                _following.value = event.metrics.extentAfter < 48;
              }
              return false;
            },
            child: SelectionArea(
              child: ListView.builder(
                controller: _scroll,
                keyboardDismissBehavior: widget.mobile
                    ? ScrollViewKeyboardDismissBehavior.onDrag
                    : ScrollViewKeyboardDismissBehavior.manual,
                padding: EdgeInsets.fromLTRB(
                  widget.mobile ? 14 : 28,
                  14,
                  widget.mobile ? 14 : 28,
                  12,
                ),
                itemCount: messages.length + (pending ? 1 : 0),
                itemBuilder: (context, index) {
                  final message = index == messages.length
                      ? null
                      : messages[index];
                  return Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: maxChatWidth),
                      child: message == null
                          ? ValueListenableBuilder(
                              valueListenable: agent.streaming,
                              builder: (_, partial, _) {
                                _follow();
                                return MessageBubble(
                                  message:
                                      partial ??
                                      const ChatMessage(
                                        author: Author.assistant,
                                      ),
                                  streaming: true,
                                );
                              },
                            )
                          : MessageBubble(
                              message: message,
                              onRetry:
                                  index == messages.length - 1 &&
                                      message.author == Author.assistant &&
                                      agent.state == AgentState.standby
                                  ? agent.retry
                                  : null,
                              onReuse:
                                  message.author == Author.user &&
                                      message.text.isNotEmpty
                                  ? () => widget.onReuse(message.text)
                                  : null,
                            ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 8,
          child: ValueListenableBuilder(
            valueListenable: _following,
            builder: (context, following, _) => following
                ? const SizedBox.shrink()
                : Center(
                    child: Material(
                      elevation: 3,
                      shape: const CircleBorder(),
                      color: Theme.of(context).colorScheme.surface,
                      child: IconButton(
                        tooltip: 'Jump to latest',
                        icon: const Icon(LucideIcons.arrowDown),
                        onPressed: () {
                          _following.value = true;
                          _follow();
                        },
                      ),
                    ),
                  ),
          ),
        ),
      ],
    );
  }
}
