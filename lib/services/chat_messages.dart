import 'package:litertlm/litertlm.dart';

import '../model/attachments.dart';
import '../model/chat_message.dart';

Message makePrompt(
  String text,
  List<PhotoAttachment> photos,
  AudioAttachment? audio,
) => Message.userContents(
  Contents([
    if (text.isNotEmpty) Content.text(text),
    for (final photo in photos) Content.imageBytes(photo.bytes),
    if (audio != null) Content.audioBytes(audio.bytes),
  ]),
);

ChatMessage visibleMessage(Message message) => ChatMessage(
  author: switch (message.role) {
    Role.user => Author.user,
    Role.model => Author.assistant,
    Role.tool => Author.tool,
    Role.system => Author.system,
  },
  text: message.text,
  status: switch (message.finishReason) {
    'cancelled' => MessageStatus.stopped,
    'error' => MessageStatus.interrupted,
    'max_tokens' => MessageStatus.limit,
    _ => MessageStatus.complete,
  },
  parts: List.unmodifiable([
    for (final part in message.contents.values)
      switch (part) {
        TextContent(:final text) => TextPart(text),
        ImageBytesContent(:final bytes) => ImagePart(bytes),
        ImageFileContent() => const ImagePart(null),
        AudioBytesContent() || AudioFileContent() => const VoicePart(),
        ToolResponseContent(:final name) => ToolPart(name),
      },
  ]),
);
