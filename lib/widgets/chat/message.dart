import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../model/chat_message.dart';
import '../rendering/markdown.dart';
import '../theme.dart';
import 'photo.dart';

class MessageBubble extends StatelessWidget {
  const MessageBubble({
    super.key,
    required this.message,
    this.streaming = false,
    this.onRetry,
    this.onReuse,
  });

  final ChatMessage message;
  final bool streaming;
  final VoidCallback? onRetry;
  final VoidCallback? onReuse;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final user = message.author == Author.user;
    final emptyReply =
        message.author == Author.assistant &&
        message.text.isEmpty &&
        !streaming;
    final status =
        message.status.label ?? (emptyReply ? 'Empty response' : null);
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final part in message.parts)
          switch (part) {
            TextPart(:final text) =>
              user
                  ? Text(text, style: theme.textTheme.bodyLarge)
                  : AgenticMarkdown(
                      content: text,
                      baseStyle: theme.textTheme.bodyLarge,
                      trailingCursor: streaming,
                      onOpenLink: (url) => _open(context, url),
                    ),
            ImagePart(:final bytes) => Padding(
              padding: const EdgeInsets.only(top: 6),
              child: bytes == null
                  ? const Text('Image unavailable')
                  : ChatPhoto(bytes),
            ),
            VoicePart() => const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(LucideIcons.audioLines, size: 18),
                SizedBox(width: 8),
                Flexible(child: Text('Voice message')),
              ],
            ),
            ToolPart(:final name) => Text('Tool completed · $name'),
          },
        if (!user && message.text.isEmpty && streaming)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox.square(
                dimension: 13,
                child: CircularProgressIndicator(
                  strokeWidth: 1.7,
                  color: colors.primary,
                ),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  'Thinking…',
                  style: TextStyle(color: colors.outline),
                ),
              ),
            ],
          ),
        if (status != null)
          Text(
            status,
            style: TextStyle(
              fontStyle: FontStyle.italic,
              color: colors.outline,
            ),
          ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 8),
      child: Column(
        crossAxisAlignment: user
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          if (user)
            FractionallySizedBox(
              widthFactor: 0.86,
              child: Align(
                alignment: Alignment.centerRight,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 17,
                    vertical: 11,
                  ),
                  decoration: BoxDecoration(
                    color: colors.primaryContainer,
                    borderRadius: BorderRadius.circular(19),
                  ),
                  child: content,
                ),
              ),
            )
          else ...[
            Row(
              children: [
                const BrandMark(size: 25),
                const SizedBox(width: 9),
                Flexible(
                  child: Text(
                    'Agentic Lite',
                    style: theme.textTheme.labelLarge,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            content,
          ],
          if (!streaming)
            Row(
              mainAxisAlignment: user
                  ? MainAxisAlignment.end
                  : MainAxisAlignment.start,
              children: [
                if (message.text.isNotEmpty)
                  IconButton(
                    tooltip: 'Copy message',
                    icon: const Icon(LucideIcons.copy, size: 16),
                    onPressed: () => copyText(context, message.text),
                  ),
                if (onRetry != null)
                  IconButton(
                    tooltip: 'Try again',
                    onPressed: onRetry,
                    icon: const Icon(LucideIcons.refreshCw, size: 16),
                  ),
                if (onReuse != null)
                  IconButton(
                    tooltip: 'Reuse prompt',
                    onPressed: onReuse,
                    icon: const Icon(LucideIcons.cornerDownLeft, size: 16),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Future<void> _open(BuildContext context, String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null ||
        !['https', 'http'].contains(uri.scheme) ||
        uri.host.isEmpty) {
      notice(context, 'Only web links can be opened.');
      return;
    }
    final open = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Open external link?'),
        content: SingleChildScrollView(child: SelectableText(url)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Open link'),
          ),
        ],
      ),
    );
    if (open != true) return;
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // A desktop URL handler might not be installed.
    }
    if (context.mounted) notice(context, 'Could not open this link.');
  }
}
