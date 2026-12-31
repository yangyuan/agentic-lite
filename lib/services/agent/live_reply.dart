import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../agent/event.dart';
import '../../model/chat_message.dart';

/// Publish the first visible token immediately. Coalesce bursts thereafter,
/// without dropping anything from the underlying response or stored transcript.
final class LiveReply extends ValueNotifier<ChatMessage?> {
  LiveReply() : super(null);

  Timer? _refresh;

  void update(ResponseBuffer buffer) {
    if (buffer.hasNoText) {
      clear();
    } else if (value == null) {
      _show(buffer);
    } else {
      _refresh ??= Timer(const Duration(milliseconds: 32), () {
        _refresh = null;
        _show(buffer);
      });
    }
  }

  void _show(ResponseBuffer buffer) {
    final text = buffer.text;
    if (text == value?.text) return;
    value = ChatMessage(
      author: Author.assistant,
      text: text,
      parts: [TextPart(text)],
    );
  }

  void clear() {
    _refresh?.cancel();
    _refresh = null;
    value = null;
  }

  @override
  void dispose() {
    _refresh?.cancel();
    super.dispose();
  }
}
