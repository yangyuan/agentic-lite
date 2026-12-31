import 'dart:typed_data';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// A thumbnail in a draft or transcript, with the original available on tap.
class ChatPhoto extends StatelessWidget {
  const ChatPhoto(this.bytes, {super.key, this.thumbnail = false});

  final Uint8List bytes;
  final bool thumbnail;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'View photo',
    child: InkWell(
      onTap: () => _show(context),
      borderRadius: BorderRadius.circular(12),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Image.memory(
          bytes,
          width: thumbnail ? null : 200,
          fit: BoxFit.cover,
          cacheWidth: thumbnail ? 180 : 480,
          errorBuilder: (_, _, _) => const Icon(LucideIcons.imageOff),
        ),
      ),
    ),
  );

  Future<void> _show(BuildContext context) => showDialog<void>(
    context: context,
    useSafeArea: false,
    builder: (context) => Dialog.fullscreen(
      backgroundColor: const Color(0xff101119),
      child: SafeArea(
        child: Stack(
          fit: StackFit.expand,
          children: [
            InteractiveViewer(
              maxScale: 8,
              child: Image.memory(
                bytes,
                fit: BoxFit.contain,
                semanticLabel: 'Attached photo',
                errorBuilder: (_, _, _) => const Center(
                  child: Text(
                    'Image unavailable',
                    style: TextStyle(color: Colors.white),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 12,
              right: 12,
              child: IconButton.filledTonal(
                tooltip: 'Close photo',
                icon: const Icon(LucideIcons.x),
                onPressed: () => Navigator.pop(context),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
