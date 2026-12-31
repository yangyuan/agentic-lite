import 'package:agentic/model/chat_message.dart';
import 'package:agentic/widgets/chat/message.dart';
import 'package:agentic/widgets/chat/transcript.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

ChatMessage _message(Author author, String text) =>
    ChatMessage(author: author, text: text, parts: [TextPart(text)]);

void main() {
  late List<ChatMessage> messages;
  late ValueNotifier<ChatMessage?> streaming;
  final list = find.byType(ListView);
  final jump = find.byTooltip('Jump to latest');

  void append(String chunk) {
    final text = streaming.value?.text ?? '';
    streaming.value = _message(Author.assistant, text + chunk);
  }

  setUp(() {
    messages = [_message(Author.user, 'Explain each step.')];
    streaming = ValueNotifier(null);
    append('One more line.\n' * 60);
  });
  tearDown(() => streaming.dispose());

  Future<ScrollPosition> showTranscript(
    WidgetTester tester, {
    bool mobile = false,
    bool generating = true,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Transcript(
            messages: List.unmodifiable(messages),
            streaming: generating ? streaming : null,
            mobile: mobile,
            onReuse: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return tester
        .state<ScrollableState>(
          find.descendant(of: list, matching: find.byType(Scrollable)).first,
        )
        .position;
  }

  Future<void> scroll(WidgetTester tester, double delta) async {
    await tester.sendEventToBinding(
      PointerScrollEvent(
        kind: PointerDeviceKind.mouse,
        position: tester.getCenter(list),
        scrollDelta: Offset(0, delta),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('small wheel steps pause following until the bottom is reached', (
    tester,
  ) async {
    final position = await showTranscript(tester);
    final start = position.pixels;
    expect(start, greaterThan(0));
    expect(position.extentAfter, 0);

    for (var i = 1; i <= 4; i++) {
      await scroll(tester, -1);
      append(' word');
      await tester.pumpAndSettle();
      expect(position.pixels, start - i);
      expect(jump, findsOneWidget);
    }

    await scroll(tester, 2);
    append('\nA new line');
    await tester.pumpAndSettle();
    expect(position.pixels, start - 2);
    expect(position.extentAfter, greaterThan(2));

    await scroll(tester, position.extentAfter);
    expect(jump, findsNothing);
    append('\nBack at the bottom');
    await tester.pumpAndSettle();
    expect(position.pixels, greaterThan(start));
    expect(position.extentAfter, 0);
  });

  testWidgets(
    'streaming never interrupts a slow drag and jump resumes following',
    (tester) async {
      final position = await showTranscript(tester, mobile: true);
      final gesture = await tester.startGesture(tester.getCenter(list));
      await gesture.moveBy(const Offset(0, 24));
      await tester.pump();
      expect(position.isScrollingNotifier.value, isTrue);
      final start = position.pixels;
      append('\nBefore the first drag update');
      await tester.pump();
      expect(position.pixels, start);
      expect(position.isScrollingNotifier.value, isTrue);
      for (var i = 1; i <= 5; i++) {
        await gesture.moveBy(const Offset(0, 2));
        append('\nLine $i');
        await tester.pump(const Duration(milliseconds: 80));
        expect(position.pixels, start - i * 2);
      }
      await gesture.up();
      await tester.pumpAndSettle();
      expect(position.pixels, start - 10);

      await tester.tap(jump);
      await tester.pumpAndSettle();
      expect(position.extentAfter, 0);
      expect(jump, findsNothing);
      append('\nOne last line');
      await tester.pumpAndSettle();
      expect(position.extentAfter, 0);
    },
  );

  testWidgets('a held gesture defers following until released', (tester) async {
    final position = await showTranscript(tester, mobile: true);
    final gesture = await tester.startGesture(tester.getCenter(list));
    await gesture.moveBy(const Offset(0, 24));
    await tester.pump();
    final start = position.pixels;
    append('\nA new line during the gesture');
    await tester.pumpAndSettle();
    expect(position.pixels, start);
    expect(position.extentAfter, greaterThan(0));

    await gesture.up();
    await tester.pumpAndSettle();
    expect(position.extentAfter, 0);
    expect(jump, findsNothing);
  });

  testWidgets(
    'long histories open at the end and resizing respects manual scrolling',
    (tester) async {
      messages.insertAll(0, [
        for (var i = 0; i < 40; i++) ...[
          _message(Author.user, 'Question $i'),
          _message(Author.assistant, 'Answer $i.\n\n' * (1 + i % 6)),
        ],
      ]);
      final position = await showTranscript(tester);
      expect(position.extentAfter, 0);
      expect(
        tester
            .widgetList<MessageBubble>(find.byType(MessageBubble))
            .last
            .streaming,
        isTrue,
      );
      await scroll(tester, -0.5);
      expect(position.extentAfter, 0.5);
      final reading = position.pixels;

      tester.view.physicalSize = const Size(800, 450);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpAndSettle();
      expect(position.pixels, reading);
      expect(jump, findsOneWidget);
      await tester.tap(jump);
      await tester.pumpAndSettle();
      expect(position.extentAfter, 0);

      tester.view.physicalSize = const Size(800, 380);
      await tester.pumpAndSettle();
      expect(position.extentAfter, 0);
    },
  );

  testWidgets(
    'finishing a reply preserves the reading position until a new prompt',
    (tester) async {
      final position = await showTranscript(tester);
      await scroll(tester, -3);
      final reading = position.pixels;
      // Rebuilding the same history can produce fresh message objects.
      messages = [_message(Author.user, messages.first.text), streaming.value!];
      await showTranscript(tester, generating: false);
      expect(position.pixels, reading);
      expect(jump, findsOneWidget);

      messages.add(_message(Author.user, 'Next question'));
      streaming.value = _message(Author.assistant, 'Answer');
      await showTranscript(tester);
      expect(position.extentAfter, 0);
      expect(jump, findsNothing);
    },
  );
}
