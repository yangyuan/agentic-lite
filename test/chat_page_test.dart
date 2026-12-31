import 'dart:async';

import 'package:agentic/main.dart';
import 'package:agentic/model/appearance.dart';
import 'package:agentic/model/catalog.dart';
import 'package:agentic/services/chat_compose.dart';
import 'package:agentic/services/sediment.dart';
import 'package:agentic/widgets/chat/composer.dart';
import 'package:agentic/widgets/chat/message.dart';
import 'package:agentic/widgets/chat/transcript.dart';
import 'package:agentic/widgets/models_dialog.dart';
import 'package:agentic/widgets/navigation.dart';
import 'package:agentic/widgets/settings_dialog.dart';
import 'package:agentic/widgets/theme.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'preview.dart';
import 'support.dart';

class _SlowIndex extends MemoryStorage {
  final resume = Completer<void>();

  @override
  Future<List<SedimentResource>> listResources({
    required String category,
    String? suffix,
    bool includePartial = false,
  }) async {
    await resume.future;
    return super.listResources(
      category: category,
      suffix: suffix,
      includePartial: includePartial,
    );
  }
}

class _SlowModels extends PreviewModels {
  _SlowModels(super.storage, super.preferences, this.probe);

  final Future<void> probe;

  @override
  Future<void> load() => probe;
}

void main() {
  late MemoryStorage storage;
  setUp(() {
    resetPreferences();
    storage = MemoryStorage();
  });

  Future<void> start(WidgetTester tester, Size size, {bool mock = true}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      mock ? previewApp(storage: storage) : MainApp(storage: storage),
    );
    await tester.pumpAndSettle();
    // A real web startup can still be waiting for the JavaScript adapter
    // probe while Flutter has no scheduled frames.
    if (!mock && find.text('Checking models…').evaluate().isNotEmpty) {
      await tester.pump(const Duration(seconds: 9));
      await tester.pumpAndSettle();
    }
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> send(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField).first, text);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
  }

  Future<void> finish(WidgetTester tester) async {
    // Async streams in a browser can yield to the event loop between tokens.
    // One time jump can leave a new timer pending after the simulated frame.
    final agent = tester.widget<ChatBox>(find.byType(ChatBox)).agent;
    for (var i = 0; i < 100 && agent.busy; i++) {
      if (kIsWeb) {
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      }
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(
      agent.busy,
      isFalse,
      reason:
          '${agent.state.name} after ${agent.streaming.value?.text.length ?? 0} characters, ${agent.messages.length} messages',
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'a slow adapter or history scan never blocks drafting or settings',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 800);
      addTearDown(tester.view.reset);
      final slow = _SlowIndex();
      final probe = Completer<void>();
      await tester.pumpWidget(
        MainApp(
          storage: slow,
          createModels: (store, prefs) =>
              _SlowModels(store, prefs, probe.future),
          createAgent: MockAgent.new,
        ),
      );
      expect(find.byType(ChatBox), findsOneWidget);
      expect(find.text('Checking models…'), findsOneWidget);
      expect(find.text('Loading saved chats…'), findsOneWidget);
      await send(tester, 'Start drafting immediately');
      expect(find.text('Start drafting immediately'), findsOneWidget);
      expect(slow.documents, isEmpty);
      await tap(tester, find.text('Settings'));
      expect(find.byType(SettingsDialog), findsOneWidget);
      await tap(tester, find.text('Cancel'));
      probe.complete();
      await tester.pumpAndSettle();
      expect(find.text('Start drafting immediately'), findsOneWidget);
      await tester.tap(find.byTooltip('Send message'));
      await finish(tester);
      expect(slow.documents.length, 1);
      expect(slow.resume.isCompleted, isFalse);
      slow.resume.complete();
      await tester.pumpAndSettle();
      expect(find.text('Loading saved chats…'), findsNothing);
      expect(find.byType(MessageBubble), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a stuck storage provider releases setup and cannot later replace choices',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 800);
      addTearDown(tester.view.reset);
      final slow = _SlowIndex();
      final model = const ModelCatalog().availableModels.first;
      slow.paths['models/${model.fileName}'] = 'late-model';
      await tester.pumpWidget(MainApp(storage: slow));
      await tester.enterText(find.byType(TextField), 'Keep my draft');
      await tester.pump(const Duration(seconds: 21));
      await tester.pumpAndSettle();
      expect(find.text('Checking models…'), findsNothing);
      expect(find.text('Loading saved chats…'), findsNothing);
      expect(find.textContaining('Restoring saved settings'), findsOneWidget);
      await tap(tester, find.text('Models'));
      expect(find.byType(ModelsDialog), findsOneWidget);
      slow.resume.complete();
      await tester.pumpAndSettle();
      final agent = tester.widget<ChatBox>(find.byType(ChatBox)).agent;
      expect(agent.busy, isFalse);
      expect(agent.models.isModelReady(model), isFalse);
      expect(find.text('Keep my draft'), findsOneWidget);
    },
  );

  testWidgets(
    'keyboard search takes focus on the first frame and leaves the draft intact',
    (tester) async {
      await start(tester, const Size(1280, 800));
      final editor = tester.widget<ChatBox>(find.byType(ChatBox));
      await tester.enterText(find.byType(TextField), 'My draft');
      expect(editor.focus.hasFocus, isTrue);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      final search = tester.widget<TextField>(find.byType(TextField).last);
      expect(search.focusNode?.hasPrimaryFocus, isTrue);
      expect(editor.focus.hasFocus, isFalse);
      tester.testTextInput.enterText('garden');
      await tester.pumpAndSettle();
      expect(find.text('garden'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(editor.controller.text, 'My draft');
      expect(editor.focus.hasPrimaryFocus, isTrue);
    },
  );

  testWidgets('a failed delete keeps the current answer and draft', (
    tester,
  ) async {
    await start(tester, const Size(390, 844));
    await send(tester, 'Keep this chat');
    await finish(tester);
    await tester.enterText(find.byType(TextField).first, 'Unsent draft');
    await tester.pump();
    storage.failDeletes = true;
    await tap(tester, find.byTooltip('Chat options').last);
    await tap(tester, find.text('Delete'));
    await tap(tester, find.text('Delete'));
    expect(find.text('Unsent draft'), findsOneWidget);
    expect(find.byType(MessageBubble), findsNWidgets(2));
    expect(storage.documents, hasLength(1));
    expect(find.textContaining('Could not update this chat'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('first run keeps the draft while opening setup', (tester) async {
    await start(tester, const Size(390, 844), mock: false);
    expect(find.text('Choose model'), findsOneWidget);
    await send(tester, 'Draft for later');
    await tester.pumpAndSettle();
    expect(find.byType(ModelsDialog), findsOneWidget);
    final models = tester.widget<ChatBox>(find.byType(ChatBox)).agent.models;
    expect(models.readOnlyNotice, isNull);
    expect(models.models, const ModelCatalog().availableModels);
    expect(find.textContaining('preview'), findsNothing);
    expect(find.textContaining('Mock'), findsNothing);
    expect(
      find.text('Download'),
      models.available ? findsOneWidget : findsNothing,
    );
    if (!models.available) {
      expect(find.textContaining('WebGPU is unavailable'), findsOneWidget);
    }
    await tap(tester, find.byTooltip('Close'));
    expect(find.text('Draft for later'), findsOneWidget);
    expect(storage.documents, isEmpty);
  });

  testWidgets('desktop chat, interrupted response, retry and new chat', (
    tester,
  ) async {
    await start(tester, const Size(1280, 800));
    expect(find.byType(ChatNavigation), findsOneWidget);
    expect(find.text('UI preview'), findsOneWidget);
    await tap(tester, find.text('Brainstorm'));
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, contains('Brainstorm'));
    await send(tester, 'Plan a trip');
    await tester.pump(const Duration(milliseconds: 340));
    expect(find.byTooltip('Stop response'), findsOneWidget);
    await tap(tester, find.byTooltip('Stop response'));
    await finish(tester);
    expect(find.text('Response stopped'), findsOneWidget);
    await tester.tap(find.byTooltip('Try again'));
    await finish(tester);
    expect(find.byType(MessageBubble), findsNWidgets(2));
    expect(find.byTooltip('Copy code'), findsOneWidget);
    expect(find.text('dart'), findsOneWidget);
    expect(storage.documents.length, 1);
    // After retry the workspace itself may have focus. Exercise the user
    // leaving the text field without unfocusing the entire route.
    final focus = tester.widget<ChatBox>(find.byType(ChatBox)).focus;
    focus.requestFocus();
    await tester.pump();
    expect(focus.hasFocus, isTrue);
    focus.unfocus();
    await tester.pump();
    expect(focus.hasFocus, isFalse);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyO);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.text('How can I help?'), findsOneWidget);
    await tap(tester, find.text('Plan a trip').first);
    expect(find.byType(MessageBubble), findsNWidgets(2));
    await tap(tester, find.byTooltip('Collapse sidebar'));
    expect(find.byTooltip('Open sidebar'), findsOneWidget);
  });

  testWidgets(
    'storage failure stays visible and the user can retry without regenerating',
    (tester) async {
      storage.failWrites = true;
      await start(tester, const Size(390, 844));
      await send(tester, 'Save me');
      await finish(tester);
      expect(storage.documents, isEmpty);
      expect(find.text('Chats are saved on this device'), findsNothing);
      expect(find.text('Unsaved changes in this window'), findsOneWidget);
      expect(find.text('Retry save'), findsOneWidget);
      storage.failWrites = false;
      await tap(tester, find.text('Retry save'));
      expect(storage.documents.length, 1);
      expect(find.text('Retry save'), findsNothing);
      expect(find.byType(MessageBubble), findsNWidgets(2));
    },
  );

  testWidgets(
    'paused downloads can be inspected and discarded without loading a model',
    (tester) async {
      final model = const ModelCatalog().defaultModel;
      final key = 'models/${model.fileName}.download';
      storage.paths[key] = 'partial';
      await start(tester, const Size(390, 844), mock: false);
      await tap(tester, find.text('Choose model'));
      expect(find.textContaining('Paused'), findsOneWidget);
      final service = tester.widget<ChatBox>(find.byType(ChatBox)).agent.models;
      expect(service.hasPartial(model), isTrue);
      expect(
        find.text('Resume'),
        service.available ? findsOneWidget : findsNothing,
      );
      await tap(tester, find.byTooltip('Discard partial download'));
      await tap(tester, find.text('Delete'));
      expect(service.hasPartial(model), isFalse);
      expect(storage.paths, isEmpty);
      expect(storage.opened, isEmpty);
    },
  );

  testWidgets('mobile drawer finds, renames, pins and deletes saved chats', (
    tester,
  ) async {
    await start(tester, const Size(390, 844));
    await send(tester, 'A small question');
    await finish(tester);
    await tap(tester, find.byTooltip('Chat options').last);
    await tap(tester, find.text('Rename'));
    await tester.enterText(find.byType(TextFormField), 'Reference notes');
    await tester.pump();
    await tap(tester, find.text('Save'));
    expect(find.text('Reference notes'), findsOneWidget);
    await tap(tester, find.byTooltip('Chat options').last);
    await tap(tester, find.text('Pin'));
    await tap(tester, find.byTooltip('New chat'));
    await tap(tester, find.byTooltip('Open sidebar'));
    expect(find.text('Pinned'), findsOneWidget);
    await tap(tester, find.text('Search chats'));
    await tester.enterText(find.byType(TextField).last, 'small question');
    await tester.pumpAndSettle();
    await tap(tester, find.text('Reference notes').last);
    await tap(tester, find.byTooltip('Chat options').last);
    await tap(tester, find.text('Delete'));
    await tap(tester, find.text('Delete'));
    expect(storage.documents, isEmpty);
    expect(find.text('How can I help?'), findsOneWidget);
  });

  testWidgets('tablet settings and temporary chat keep controls accessible', (
    tester,
  ) async {
    await start(tester, const Size(820, 1000));
    await tap(tester, find.byTooltip('Settings'));
    expect(find.byType(SettingsDialog), findsOneWidget);
    await tap(tester, find.text('Dark'));
    expect(
      Theme.of(tester.element(find.byType(ChatBox))).brightness,
      Brightness.dark,
    );
    await tester.enterText(find.byType(TextField).last, 'Use examples.');
    await tap(tester, find.text('Save changes'));
    expect(
      Theme.of(tester.element(find.byType(ChatBox))).brightness,
      Brightness.dark,
    );
    await tap(tester, find.text('Temporary'));
    await send(tester, 'Ephemeral message');
    await finish(tester);
    expect(storage.documents, isEmpty);
    await tap(tester, find.byTooltip('New chat'));
    await tap(tester, find.text('Cancel'));
    expect(find.byType(MessageBubble), findsNWidgets(2));
  });

  testWidgets(
    'changing appearance preserves the reading position and jump control',
    (tester) async {
      await start(tester, const Size(1280, 440));
      await send(tester, 'How do I prepare for a long trip?');
      await finish(tester);
      final transcript = find.byType(Transcript);
      final list = find.descendant(
        of: transcript,
        matching: find.byType(ListView),
      );
      final controller = tester.widget<ListView>(list).controller!;
      expect(controller.position.extentAfter, 0);
      controller.position.pointerScroll(-4);
      await tester.pumpAndSettle();
      final reading = controller.offset;
      expect(controller.position.extentAfter, 4);
      await tap(tester, find.text('Settings'));
      await tap(tester, find.text('Dark'));
      expect(Theme.of(tester.element(transcript)).brightness, Brightness.dark);
      expect(controller.offset, reading);
      await tap(tester, find.text('Cancel'));
      expect(controller.offset, reading);
      await tap(tester, find.byTooltip('Jump to latest'));
      expect(controller.position.extentAfter, 0);
      expect(find.byTooltip('Jump to latest'), findsNothing);
    },
  );

  testWidgets('brightness changes across the app while only Save persists it', (
    tester,
  ) async {
    await start(tester, const Size(1280, 840));
    final agent = tester.widget<ChatBox>(find.byType(ChatBox)).agent;
    Brightness workspace() =>
        Theme.of(tester.element(find.byType(ChatBox))).brightness;
    void expectAppearance(Brightness brightness) {
      expect(workspace(), brightness);
      expect(
        Theme.of(tester.element(find.text('Save changes'))).brightness,
        brightness,
      );
    }

    await tester.enterText(find.byType(TextField), 'Keep this draft');
    await tap(tester, find.text('Settings'));
    await tap(tester, find.text('Dark'));
    expectAppearance(Brightness.dark);
    expect(agent.preferences.theme, AppearanceMode.system);
    await tap(tester, find.text('Light'));
    expectAppearance(Brightness.light);
    await tap(tester, find.text('Dark'));
    await tap(tester, find.text('Cancel'));
    expect(workspace(), Brightness.light);

    await tap(tester, find.text('Settings'));
    await tap(tester, find.text('Dark'));
    await tap(tester, find.text('Save changes'));
    expect(agent.preferences.theme, AppearanceMode.dark);
    expect(workspace(), Brightness.dark);
    await tap(tester, find.text('Settings'));
    await tap(tester, find.text('System'));
    expectAppearance(Brightness.light);
    final platform = tester.binding.platformDispatcher;
    addTearDown(platform.clearPlatformBrightnessTestValue);
    platform.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    expectAppearance(Brightness.dark);
    platform.platformBrightnessTestValue = Brightness.light;
    await tester.pumpAndSettle();
    expectAppearance(Brightness.light);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(SettingsDialog), findsNothing);
    expect(workspace(), Brightness.dark);
    expect(find.text('Keep this draft'), findsOneWidget);
  });

  testWidgets(
    'accent changes across the app and saved colors persist across theme changes',
    (tester) async {
      await start(tester, const Size(1280, 840));
      final agent = tester.widget<ChatBox>(find.byType(ChatBox)).agent;
      Color active() =>
          Theme.of(tester.element(find.byType(ChatBox))).colorScheme.primary;
      final original = active();
      await tap(tester, find.text('Settings'));
      await tap(tester, find.byTooltip('Blue'));
      expect(
        active(),
        appTheme(
          Brightness.light,
          accent: accentChoices['Blue']!,
        ).colorScheme.primary,
      );
      expect(
        Theme.of(tester.element(find.text('Save changes'))).colorScheme.primary,
        active(),
      );
      await tap(tester, find.text('Cancel'));
      expect(active(), original);
      expect(agent.preferences.accent, defaultAccent);
      await tap(tester, find.text('Settings'));
      await tap(tester, find.byTooltip('Custom color'));
      final field = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == 'Hex color',
      );
      await tester.enterText(field, 'invalid');
      await tester.pumpAndSettle();
      expect(active(), original);
      expect(find.text('Enter six hex digits.'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Save changes'),
            )
            .onPressed,
        isNull,
      );
      await tester.enterText(field, '#AC3472');
      await tester.pumpAndSettle();
      const custom = Color(0xFFAC3472);
      expect(
        active(),
        appTheme(Brightness.light, accent: custom).colorScheme.primary,
      );
      await tap(tester, find.text('Save changes'));
      expect(
        active(),
        appTheme(Brightness.light, accent: custom).colorScheme.primary,
      );
      expect(active(), isNot(original));
      await tap(tester, find.byTooltip('Use dark theme'));
      expect(agent.preferences.accent, custom);
      expect(
        active(),
        appTheme(Brightness.dark, accent: custom).colorScheme.primary,
      );
      expect(agent.busy, isFalse);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(previewApp(storage: storage));
      await tester.pumpAndSettle();
      expect(
        active(),
        appTheme(Brightness.dark, accent: custom).colorScheme.primary,
      );
      await tap(tester, find.text('Settings'));
      expect(find.text('AC3472'), findsOneWidget);
      await tap(tester, find.byTooltip('Teal'));
      await tap(tester, find.text('Save changes'));
      await tap(tester, find.byTooltip('Use light theme'));
      expect(active(), original);
    },
  );

  testWidgets(
    'small screen wraps accent controls, keeping the save button reachable',
    (tester) async {
      await start(tester, const Size(320, 568));
      await tap(tester, find.byTooltip('Open sidebar'));
      await tap(tester, find.text('Settings'));
      final swatch = find.byTooltip('Rose');
      await tester.ensureVisible(swatch);
      await tap(tester, swatch);
      await tap(tester, find.text('Save changes'));
      final prefs = tester
          .widget<ChatBox>(find.byType(ChatBox))
          .agent
          .preferences;
      expect(prefs.accent, accentChoices['Rose']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('new and existing chats keep independent text and image drafts', (
    tester,
  ) async {
    await start(tester, const Size(1280, 800));
    await send(tester, 'Saved question');
    await finish(tester);
    final box = tester.widget<ChatBox>(find.byType(ChatBox));
    await tester.enterText(find.byType(TextField), 'A follow-up');
    final photo = PhotoAttachment(name: 'test.jpg', bytes: Uint8List(12));
    box.compose.addPhotoAttachment(photo);
    await tester.pumpAndSettle();
    await tap(tester, find.text('New chat').first);
    expect(box.compose.photoAttachments, isEmpty);
    expect(box.controller.text, isEmpty);
    await tester.enterText(find.byType(TextField), 'New prompt');
    await tap(tester, find.text('Saved question').first);
    expect(box.controller.text, 'A follow-up');
    expect(box.compose.photoAttachments.single, same(photo));
    await tap(tester, find.byTooltip('View photo'));
    expect(find.byType(InteractiveViewer), findsOneWidget);
    await tap(tester, find.byTooltip('Close photo'));
    await tap(tester, find.byTooltip('Remove photo'));
    await tap(tester, find.text('New chat').first);
    expect(box.controller.text, 'New prompt');
    expect(box.compose.photoAttachments, isEmpty);
  });

  testWidgets('keyboard settings allow line breaks and explicit send', (
    tester,
  ) async {
    await start(tester, const Size(1280, 800));
    await tap(tester, find.text('Settings'));
    await tap(tester, find.text('Send with Enter'));
    await tap(tester, find.text('Save changes'));
    await send(tester, 'Line one');
    expect(find.byType(MessageBubble), findsNothing);
    final field = tester.widget<TextField>(find.byType(TextField));
    // Hardware key simulation does not invoke the system text input method.
    // Exercise its editing update separately.
    expect(field.controller!.text.trim(), 'Line one');
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'Line one\nLine two',
        selection: TextSelection.collapsed(offset: 17),
      ),
    );
    await tester.pump();
    expect(field.controller!.text, 'Line one\nLine two');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await finish(tester);
    expect(find.byType(MessageBubble), findsNWidgets(2));
    expect(storage.documents.length, 1);
  });

  testWidgets(
    'scaled text and a tablet keyboard keep the conversation accessible',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await start(tester, const Size(740, 600));
      await send(tester, 'One message');
      await finish(tester);
      for (final size in const [
        Size(800, 620),
        Size(1050, 610),
        Size(320, 568),
      ]) {
        tester.view.physicalSize = size;
        tester.view.viewInsets = const FakeViewPadding(bottom: 390);
        await tester.pumpAndSettle();
        expect(find.byType(ChatBox), findsOneWidget);
      }
    },
  );

  testWidgets(
    'resizing among phone, split screen and desktop retains focus and content',
    (tester) async {
      await start(tester, const Size(1440, 900));
      await tester.enterText(find.byType(TextField), 'Draft');
      for (final size in const [
        Size(1024, 768),
        Size(720, 540),
        Size(719, 420),
        Size(320, 568),
        Size(844, 390),
        Size(380, 280),
        Size(320, 210),
        Size(1280, 740),
      ]) {
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        expect(find.text('Draft'), findsOneWidget);
        if (size.width >= 720) {
          expect(
            tester.getSize(find.byType(ChatNavigation).first).height,
            size.height,
          );
        }
        expect(tester.takeException(), isNull);
      }
      await send(tester, 'One message');
      await finish(tester);
      for (final size in const [
        Size(360, 640),
        Size(320, 568),
        Size(844, 390),
      ]) {
        tester.view.physicalSize = size;
        tester.view.viewInsets = const FakeViewPadding(bottom: 236);
        await tester.pumpAndSettle();
        expect(find.byType(ChatBox), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    },
  );
}
