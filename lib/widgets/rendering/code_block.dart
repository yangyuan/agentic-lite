import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../theme.dart';

class CodeBlock extends StatelessWidget {
  const CodeBlock({
    super.key,
    required this.language,
    required this.code,
    required this.style,
  });

  final String language;
  final String code;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const SizedBox(width: 14),
              Icon(LucideIcons.codeXml, size: 16, color: colors.outline),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  language,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style.copyWith(
                    fontSize: 13,
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Copy code',
                icon: const Icon(LucideIcons.copy, size: 16),
                onPressed: () => copyText(context, code),
              ),
            ],
          ),
          const Divider(),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(14),
            child: Text(
              code,
              style: style.copyWith(
                fontFamily: 'DM Mono',
                fontSize: (style.fontSize ?? 16) * .9,
                fontFamilyFallback: const ['Menlo', 'Monaco', 'Consolas'],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
