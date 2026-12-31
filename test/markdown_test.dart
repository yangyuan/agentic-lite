import 'package:agentic/widgets/rendering/code_block.dart';
import 'package:agentic/widgets/rendering/markdown.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> render(
    WidgetTester tester,
    String content, {
    bool streaming = false,
    ValueChanged<String>? open,
  }) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 288,
          child: SingleChildScrollView(
            child: SelectionArea(
              child: AgenticMarkdown(
                content: content,
                trailingCursor: streaming,
                onOpenLink: open,
              ),
            ),
          ),
        ),
      ),
    ),
  );

  testWidgets(
    'streaming avoids a tree per token and formatted code preserves literal text',
    (tester) async {
      const answer =
          'Example\n\n```dart\nif (a < b && b > 0) print("ok");\n```';
      await render(tester, answer, streaming: true);
      expect(find.byType(CodeBlock), findsNothing);
      await render(tester, answer);
      expect(find.byType(CodeBlock), findsOneWidget);
      expect(find.text('dart'), findsOneWidget);
      expect(
        tester.widget<CodeBlock>(find.byType(CodeBlock)).code,
        'if (a < b && b > 0) print("ok");',
      );
      expect(find.byTooltip('Copy code'), findsOneWidget);
    },
  );

  testWidgets(
    'large ordinals, excessive nesting and long raw output stay readable',
    (tester) async {
      const ordinal =
          '12345678901234567890123456789012345. Literal list marker';
      await render(tester, ordinal);
      expect(find.text(ordinal, findRichText: true), findsOneWidget);
      for (final raw in ['${'- ' * 500}end', '${'_' * 33000}end']) {
        await render(tester, raw);
        expect(find.text(raw), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'nested lists, tasks, quotes and wide tables fit compact layouts',
    (tester) async {
      await render(tester, '''
## Overview

1. An item with **emphasis**
   - nested
   - [x] done

> A quotation with `code`

| First | Second | Third |
|:------|:------:|------:|
| hello | *there* | 3 |
''');
      expect(find.byType(Table), findsOneWidget);
      expect(find.text('nested', findRichText: true), findsOneWidget);
      expect(find.textContaining('done', findRichText: true), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'links and images require an explicit action and never auto-fetch',
    (tester) async {
      final opened = <String>[];
      await render(
        tester,
        '![diagram](https://example.org/image) [Read](https://example.org/docs)',
        open: opened.add,
      );
      expect(find.byType(Image), findsNothing);
      expect(opened, isEmpty);
      await tester.tap(find.text('Read'));
      expect(opened.single, 'https://example.org/docs');
      await tester.tap(find.text('[Image] diagram'));
      expect(opened.last, 'https://example.org/image');
    },
  );
}
