import 'package:markdown/markdown.dart' as md;
import 'package:material_ui/material_ui.dart';

import 'code_block.dart';

/// Only render Flutter text and controls. Markdown never creates a web view,
/// executes HTML or fetches an image without the user opening a link.
final class MarkdownBlocks {
  const MarkdownBlocks({
    required this.style,
    required this.colors,
    required this.onOpenLink,
  });

  final TextStyle style;
  final ColorScheme colors;
  final ValueChanged<String>? onOpenLink;

  static const _headings = {
    'h1': 20.0,
    'h2': 18.0,
    'h3': 16.0,
    'h4': 15.0,
    'h5': 14.0,
    'h6': 14.0,
  };

  Widget render(List<md.Node> nodes, {double gap = 12}) {
    final blocks = <Widget>[];
    final inline = <md.Node>[];

    void finishInline() {
      if (inline.isEmpty) return;
      blocks.add(_paragraph(inline));
      inline.clear();
    }

    for (final node in nodes) {
      final block = node is md.Element ? _block(node) : null;
      if (block == null) {
        inline.add(node);
      } else {
        finishInline();
        blocks.add(block);
      }
    }
    finishInline();
    if (blocks.length == 1) return blocks.single;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (index, block) in blocks.indexed) ...[
          if (index > 0) SizedBox(height: gap),
          block,
        ],
      ],
    );
  }

  Widget? _block(md.Element node) {
    final children = node.children ?? const <md.Node>[];
    if (_headings[node.tag] case final size?) {
      return _paragraph(
        children,
        textStyle: style.copyWith(fontSize: size, fontWeight: FontWeight.w700),
      );
    }
    return switch (node.tag) {
      'p' => _paragraph(children),
      'ul' || 'ol' => _list(node),
      'blockquote' => Container(
        padding: const EdgeInsets.fromLTRB(12, 6, 10, 6),
        decoration: BoxDecoration(
          color: colors.surfaceContainerHigh,
          border: Border(left: BorderSide(width: 3, color: colors.primary)),
        ),
        child: render(children),
      ),
      'pre' => _code(node),
      'table' => _table(node),
      'hr' => Divider(color: colors.outlineVariant),
      _ => null,
    };
  }

  Widget _list(md.Element list) {
    final start = int.tryParse(list.attributes['start'] ?? '') ?? 1;
    final items = list.children!.whereType<md.Element>().indexed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (index, item) in items)
          Padding(
            padding: EdgeInsets.only(top: index == 0 ? 0 : 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (item.attributes['class'] != 'task-list-item')
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Text(
                      list.tag == 'ol' ? '${start + index}.' : '•',
                      style: style,
                    ),
                  ),
                Expanded(child: render(item.children ?? const [], gap: 4)),
              ],
            ),
          ),
      ],
    );
  }

  Widget _code(md.Element block) {
    final code = block.children?.whereType<md.Element>().firstOrNull;
    final language = code?.attributes['class']?.replaceFirst('language-', '');
    final text = block.textContent;
    // The parser adds a line terminator to the fenced block.
    final body = text.endsWith('\n')
        ? text.substring(0, text.length - 1)
        : text;
    return CodeBlock(language: language ?? 'Code', code: body, style: style);
  }

  Widget _table(md.Element table) {
    final rows = [
      for (final group in table.children!.whereType<md.Element>())
        for (final row in group.children!.whereType<md.Element>())
          row.children!.whereType<md.Element>().toList(),
    ];
    if (rows.isEmpty || rows.first.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (_, bounds) {
        final columnWidth = (bounds.maxWidth / rows.first.length).clamp(
          120.0,
          360.0,
        );
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Table(
            defaultColumnWidth: FixedColumnWidth(columnWidth.toDouble()),
            border: TableBorder.all(color: colors.outlineVariant),
            children: [
              for (final row in rows)
                TableRow(
                  children: [
                    for (final cell in row)
                      ColoredBox(
                        color: cell.tag == 'th'
                            ? colors.surfaceContainerHigh
                            : colors.surface,
                        child: Padding(
                          padding: const EdgeInsets.all(9),
                          child: _paragraph(
                            cell.children ?? const [],
                            align: switch (cell.attributes['align']) {
                              'center' => TextAlign.center,
                              'right' => TextAlign.right,
                              _ => TextAlign.left,
                            },
                            textStyle: cell.tag == 'th'
                                ? style.copyWith(fontWeight: FontWeight.w700)
                                : style,
                          ),
                        ),
                      ),
                  ],
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _paragraph(
    List<md.Node> nodes, {
    TextStyle? textStyle,
    TextAlign? align,
  }) => Text.rich(
    TextSpan(children: nodes.map(_inline).toList()),
    style: textStyle ?? style,
    textAlign: align,
    selectionColor: colors.primary.withValues(alpha: .28),
  );

  InlineSpan _inline(md.Node node) {
    if (node is! md.Element) return TextSpan(text: node.textContent);
    switch (node.tag) {
      case 'br':
        return const TextSpan(text: '\n');
      case 'input':
        final checked = node.attributes.containsKey('checked');
        return WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Padding(
            padding: const EdgeInsets.only(right: 5),
            child: Icon(
              checked
                  ? Icons.check_box_outlined
                  : Icons.check_box_outline_blank,
              size: 17,
              color: colors.primary,
              semanticLabel: checked ? 'Completed' : 'Incomplete',
            ),
          ),
        );
      case 'a':
        return _link(node.textContent, node.attributes['href']);
      case 'img':
        final alt = node.attributes['alt'] ?? '';
        return _link(
          alt.isEmpty ? 'Image' : '[Image] $alt',
          node.attributes['src'],
        );
    }
    final decoration = switch (node.tag) {
      'strong' => const TextStyle(fontWeight: FontWeight.w700),
      'em' => const TextStyle(fontStyle: FontStyle.italic),
      'del' => const TextStyle(decoration: TextDecoration.lineThrough),
      'code' => TextStyle(
        fontFamily: 'DM Mono',
        fontSize: (style.fontSize ?? 16) * .9,
        backgroundColor: colors.surfaceContainerHighest,
      ),
      _ => null,
    };
    return TextSpan(
      style: decoration,
      children: node.children?.map(_inline).toList(),
    );
  }

  InlineSpan _link(String label, String? url) {
    final open = onOpenLink;
    final linkStyle = style.copyWith(
      color: colors.primary,
      decoration: TextDecoration.underline,
    );
    if (open == null || url == null) {
      return TextSpan(text: label, style: linkStyle);
    }
    return WidgetSpan(
      alignment: PlaceholderAlignment.middle,
      child: Tooltip(
        message: url,
        child: InkWell(
          onTap: () => open(url),
          child: Text(label, style: linkStyle),
        ),
      ),
    );
  }
}
