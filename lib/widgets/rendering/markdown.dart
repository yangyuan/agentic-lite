import 'package:markdown/markdown.dart' as md;
import 'package:material_ui/material_ui.dart';

import 'markdown_blocks.dart';

/// Streaming text changes frequently. Only completed answers need a syntax
/// tree, which remains valid across rebuilds and theme changes.
class AgenticMarkdown extends StatefulWidget {
  const AgenticMarkdown({
    super.key,
    required this.content,
    this.baseStyle,
    this.trailingCursor = false,
    this.onOpenLink,
  });

  final String content;
  final TextStyle? baseStyle;
  final bool trailingCursor;
  final ValueChanged<String>? onOpenLink;

  @override
  State<AgenticMarkdown> createState() => _AgenticMarkdownState();
}

class _AgenticMarkdownState extends State<AgenticMarkdown> {
  List<md.Node>? _document;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  @override
  void didUpdateWidget(AgenticMarkdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.trailingCursor != oldWidget.trailingCursor ||
        widget.content != oldWidget.content) {
      _prepare();
    }
  }

  void _prepare() {
    _document = widget.trailingCursor ? null : _parse(widget.content);
  }

  // A model can produce arbitrarily long or deeply nested source. A readable
  // plain-text fallback preserves the entire answer and keeps it selectable.
  static List<md.Node>? _parse(String source) {
    if (source.length > 32768) return null;
    var lines = 0;
    for (final line in source.split('\n')) {
      if (++lines > 512 || _deepNesting.hasMatch(line)) return null;
    }
    try {
      final document = md.Document(
        extensionSet: md.ExtensionSet.gitHubFlavored,
        encodeHtml: false,
      ).parse(source);
      return _bounded(document) ? document : null;
    } on FormatException {
      return null;
    } on StackOverflowError {
      return null;
    }
  }

  static final _deepNesting = RegExp(r'^(?:[ \t]*(?:>|[-*+] |\d{1,9}\. )){12}');

  static bool _bounded(List<md.Node> nodes) {
    var count = 0;
    bool visit(List<md.Node> nodes, int depth) {
      if (depth > 24) return false;
      for (final node in nodes) {
        if (++count > 2048) return false;
        if (node case md.Element(children: final children?)) {
          if (!visit(children, depth + 1)) return false;
        }
      }
      return true;
    }

    return visit(nodes, 0);
  }

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style.merge(widget.baseStyle);
    final colors = Theme.of(context).colorScheme;
    if (widget.trailingCursor) {
      return Text.rich(
        TextSpan(
          text: widget.content,
          children: [
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: SelectionContainer.disabled(
                child: Container(
                  width: 1.5,
                  height: style.fontSize ?? 16,
                  margin: const EdgeInsets.only(left: 2),
                  color: colors.primary,
                ),
              ),
            ),
          ],
        ),
        style: style,
      );
    }
    final document = _document;
    if (document == null || document.isEmpty) {
      return Text(widget.content, style: style);
    }
    return MarkdownBlocks(
      style: style,
      colors: colors,
      onOpenLink: widget.onOpenLink,
    ).render(document);
  }
}
