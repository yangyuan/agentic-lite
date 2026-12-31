import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../model/chat_message.dart';
import '../theme.dart';
import 'message.dart';

class Transcript extends StatefulWidget {
  const Transcript({
    super.key,
    required this.messages,
    required this.mobile,
    required this.onReuse,
    this.streaming,
    this.onRetry,
  });

  final List<ChatMessage> messages;
  final ValueListenable<ChatMessage?>? streaming;
  final bool mobile;
  final ValueChanged<String> onReuse;
  final VoidCallback? onRetry;

  @override
  State<Transcript> createState() => _TranscriptState();
}

class _TranscriptState extends State<Transcript> {
  final _scroll = ScrollController();
  final _following = ValueNotifier(true);

  @override
  void didUpdateWidget(Transcript oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A new prompt opts back in. Completing a reply or rebuilding the same
    // history must leave the reader where they are.
    final added = widget.messages.skip(oldWidget.messages.length);
    if (added.any((message) => message.author == Author.user)) {
      _following.value = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _followLatest());
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _following.dispose();
    super.dispose();
  }

  void _followLatest() {
    if (!mounted || !_following.value || !_scroll.hasClients) return;
    final position = _scroll.position;
    // Even a jump to the current offset cancels a drag or a fling.
    if (position.isScrollingNotifier.value || position.extentAfter == 0) return;
    position.jumpTo(position.maxScrollExtent);
  }

  bool _onScroll(ScrollNotification event) {
    if (event.depth != 0) return false;
    if (event is ScrollUpdateNotification && (event.scrollDelta ?? 0) != 0) {
      // The first pixel away from the end belongs to the reader.
      _following.value = event.metrics.extentAfter == 0;
    } else if (event is ScrollEndNotification &&
        _following.value &&
        event.metrics.extentAfter > 0) {
      // Content grew during a gesture. Flutter marks the position idle
      // after dispatching ScrollEnd, so check again once it has finished.
      scheduleMicrotask(_followLatest);
    }
    return false;
  }

  bool _onMetricsChanged(ScrollMetricsNotification event) {
    if (event.depth != 0) return false;
    if (event.metrics.extentAfter == 0) {
      // A resize or a shorter answer can bring the end back into view.
      _following.value = true;
    } else {
      _followLatest();
    }
    return false;
  }

  Widget _message(int index) {
    final message = widget.messages[index];
    return MessageBubble(
      message: message,
      onRetry:
          index == widget.messages.length - 1 &&
              message.author == Author.assistant
          ? widget.onRetry
          : null,
      onReuse: message.author == Author.user && message.text.isNotEmpty
          ? () => widget.onReuse(message.text)
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final messages = widget.messages;
    final streaming = widget.streaming;
    final pending =
        streaming != null && messages.lastOrNull?.author != Author.assistant
        ? ValueListenableBuilder(
            valueListenable: streaming,
            builder: (_, partial, _) => MessageBubble(
              message: partial ?? const ChatMessage(author: Author.assistant),
              streaming: true,
            ),
          )
        : null;
    return Stack(
      children: [
        NotificationListener<ScrollMetricsNotification>(
          onNotification: _onMetricsChanged,
          child: NotificationListener<ScrollNotification>(
            onNotification: _onScroll,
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
                itemCount: messages.length + (pending == null ? 0 : 1),
                itemBuilder: (context, index) => Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: maxChatWidth),
                    child: index == messages.length ? pending : _message(index),
                  ),
                ),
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
                          _scroll.jumpTo(_scroll.position.maxScrollExtent);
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
