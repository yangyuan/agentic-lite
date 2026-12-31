import 'dart:typed_data';

import 'package:characters/characters.dart';

enum Author { user, assistant, tool, system }

enum MessageStatus {
  complete,
  stopped,
  interrupted,
  limit;

  String? get label => switch (this) {
    complete => null,
    stopped => 'Response stopped',
    interrupted => 'Response interrupted',
    limit => 'Chat context limit reached',
  };
}

sealed class ChatPart {
  const ChatPart();
}

final class TextPart extends ChatPart {
  const TextPart(this.text);
  final String text;
}

final class ImagePart extends ChatPart {
  const ImagePart(this.bytes);
  final Uint8List? bytes;
}

final class VoicePart extends ChatPart {
  const VoicePart();
}

final class ToolPart extends ChatPart {
  const ToolPart(this.name);
  final String name;
}

/// What a user can see or copy. Engine handles, private channels and serialized
/// tool payloads never need to cross the presentation boundary.
final class ChatMessage {
  const ChatMessage({
    required this.author,
    this.parts = const [],
    this.text = '',
    this.status = MessageStatus.complete,
  });

  final Author author;
  final List<ChatPart> parts;
  final String text;
  final MessageStatus status;

  String get title {
    final singleLine = text.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (singleLine.isNotEmpty) return singleLine.characters.take(64).toString();
    return parts.any((part) => part is VoicePart)
        ? 'Voice message'
        : 'Image conversation';
  }
}

String transcriptMarkdown(String title, Iterable<ChatMessage> messages) => [
  '# $title',
  for (final message in messages) ...[
    switch (message.author) {
      Author.user => '## You',
      Author.assistant => '## Agentic Lite',
      Author.tool => '## Tool',
      Author.system => '## System',
    },
    for (final part in message.parts)
      switch (part) {
        TextPart(:final text) => text,
        VoicePart() => '[Voice message]',
        ImagePart() => '[Image]',
        ToolPart(:final name) => '[Tool response · $name]',
      },
    if (message.status.label case final label?) '[$label]',
  ],
].join('\n\n');
