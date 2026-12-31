import 'package:litertlm/litertlm.dart';

/// The last 0.0.15 chunk contains metadata, not the response text. Tool
/// results, if any, separate model rounds within a single user turn.
final class ResponseBuffer {
  final _text = StringBuffer();
  final _toolCalls = <ToolCall>[];
  final _channels = <String, StringBuffer>{};

  bool get hasNoText => _text.isEmpty;
  String get text => _text.toString();

  Message? get partial =>
      _text.isEmpty && _toolCalls.isEmpty && _channels.isEmpty
      ? null
      : _message();

  /// Returns only complete messages. The UI can paint [partial] in between.
  Iterable<Message> add(Message chunk) sync* {
    if (chunk.role == Role.tool) {
      if (partial case final response?) yield response;
      _clear();
      yield chunk;
      return;
    }
    _text.write(chunk.text);
    _toolCalls.addAll(chunk.toolCalls);
    for (final entry in chunk.channels.entries) {
      (_channels[entry.key] ??= StringBuffer()).write(entry.value);
    }
    if (chunk.isEndOfTurn) {
      yield _message(end: chunk);
      _clear();
    }
  }

  Message _message({Message? end}) => Message.model(
    contents: Contents.text(_text.toString()),
    toolCalls: List.unmodifiable(_toolCalls),
    channels: Map.unmodifiable(
      _channels.map((key, value) => MapEntry(key, value.toString())),
    ),
    finishReason: end?.finishReason,
    executorStats: end?.executorStats,
  );

  void _clear() {
    _text.clear();
    _toolCalls.clear();
    _channels.clear();
  }
}
