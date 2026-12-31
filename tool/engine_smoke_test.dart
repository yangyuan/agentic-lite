// Opt in with --dart-define=MODEL_PATH=<absolute path to Gemma 4 E2B IT>.
// Uses the native agent worker and CPU engine without a desktop window.
@Timeout(Duration(minutes: 10))
library;

import 'dart:async';
import 'dart:io';

import 'package:agentic/main.dart';
import 'package:agentic/model/appearance.dart';
import 'package:agentic/model/catalog.dart';
import 'package:agentic/model/model_transfer.dart';
import 'package:agentic/services/agent.dart';
import 'package:agentic/services/history.dart';
import 'package:agentic/services/model.dart';
import 'package:agentic/services/preferences.dart';
import 'package:agentic/services/sediment/service_io.dart';
import 'package:agentic/widgets/chat/composer.dart';
import 'package:agentic/widgets/chat/message.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litertlm/litertlm.dart' show Message, Content, Contents;
import 'package:material_ui/material_ui.dart' show TextField, Size, SizedBox;
import 'package:shared_preferences/shared_preferences.dart';

import '../test/support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final model = ModelCatalog.models.first;
  late Directory scratch;
  late String importedPath;
  setUpAll(() async {
    const file = String.fromEnvironment('MODEL_PATH');
    expect(
      file,
      isNotEmpty,
      reason:
          'Supply the local Gemma E2B file with --dart-define=MODEL_PATH=...',
    );
    final source = File(file).absolute;
    expect(await source.length(), model.file!.bytes);
    // Even the engine's generated executor caches belong in an isolated
    // directory. Never open the original user-supplied path in LiteRT-LM.
    scratch = await Directory.systemTemp.createTemp('agentic_model_');
    addTearDown(() => scratch.delete(recursive: true));
    final disk = createPlatformSedimentService(root: scratch);
    resetPreferences();
    final library = ModelService(disk, SharedPreferencesAsync());
    final elapsed = Stopwatch()..start();
    try {
      await library.load();
      final installing = library.importFile(
        model,
        source.openRead(),
        await source.length(),
      );
      final task = library.transfer(model)!;
      final phases = <TransferPhase>{};
      task.addListener(() {
        if (phases.add(task.phase)) {
          debugPrint('Model ${task.phase.name} at ${elapsed.elapsed}');
        }
      });
      await installing;
      expect(library.isModelReady(model), isTrue, reason: library.error(model));
      expect(phases, containsAllInOrder(TransferPhase.values));
      await library.savePreference(ModelPreference.defaults(model));
      importedPath = library.config!.modelPath;
      expect(importedPath, isNot(source.path));
      debugPrint('Verified model import in ${elapsed.elapsed}');
    } finally {
      library.dispose();
      disk.dispose();
    }
  });

  test(
    'native Gemma CPU streaming, cancellation and context restoration',
    () async {
      final disk = createPlatformSedimentService(root: scratch);
      final prefs = SharedPreferencesAsync();
      final models = ModelService(disk, prefs);
      await models.load();
      expect(models.config?.modelPath, importedPath);
      final settings = Preferences(prefs);
      await settings.save(
        theme: AppearanceMode.system,
        instruction: 'Answer in English, as briefly as possible.',
        maxTokens: 64,
        sendOnEnter: true,
      );
      final history = ChatHistory(disk);
      final agent = AgentService(
        models: models,
        preferences: settings,
        history: history,
      );
      addTearDown(() async {
        await models.unload();
        await agent.ready;
        agent.dispose();
        models.dispose();
        history.dispose();
        settings.dispose();
        disk.dispose();
      });
      await agent.ready;
      debugPrint('CPU engine ready');
      expect(agent.state, AgentState.standby, reason: agent.error);
      var chunks = 0;
      agent.streaming.addListener(() {
        if (agent.streaming.value?.text.isNotEmpty == true) chunks++;
      });
      await agent.send(
        Message.user(
          'Remember my favorite color is indigo. What color did I name?',
        ),
      );
      expect(agent.error, isNull);
      expect(chunks, greaterThan(0));
      expect(agent.messages.last.status, MessageStatus.complete);
      expect(agent.messages.last.text.toLowerCase(), contains('indigo'));
      debugPrint('First reply complete');
      final id = agent.chatId!;
      await agent.openChat(null);
      expect(agent.messages, isEmpty);

      var cancelled = false;
      void stopAfterText() {
        if (!cancelled && agent.streaming.value?.text.isNotEmpty == true) {
          cancelled = true;
          unawaited(agent.stop());
        }
      }

      agent.streaming.addListener(stopAfterText);
      await agent.send(Message.user('Count from one to fifty in words.'));
      agent.streaming.removeListener(stopAfterText);
      expect(cancelled, isTrue);
      debugPrint('Stopped a live turn');
      expect(agent.messages.last.status, MessageStatus.stopped);
      expect(agent.state, AgentState.standby, reason: agent.error);
      expect(await agent.openChat(id), isTrue);
      await agent.send(Message.user('What was my favorite color? One word.'));
      expect(agent.error, isNull);
      expect(agent.messages.last.text.toLowerCase(), contains('indigo'));
      expect(history.chats, hasLength(2));
      expect((await history.messages(id)).length, 4);
      debugPrint('History replay complete');
      const fixtures = String.fromEnvironment('FIXTURES');
      if (fixtures.isNotEmpty) {
        final photo = await File(
          '$fixtures/images/colored_rect_163_586_615_957.jpg',
        ).readAsBytes();
        final audio = await File('$fixtures/audio/have_a_wonderful_day.wav')
            .readAsBytes();
        for (final input in [
          [Content.text('Describe the image.'), Content.imageBytes(photo)],
          [
            Content.text('Transcribe this recording.'),
            Content.audioBytes(audio),
          ],
        ]) {
          expect(await agent.openChat(null), isTrue);
          await agent.send(Message.userContents(Contents(input)));
          expect(agent.error, isNull);
          expect(agent.messages.last.text, isNotEmpty);
          final mediaId = agent.chatId!;
          expect(await agent.openChat(null), isTrue);
          expect(await agent.openChat(mediaId), isTrue);
          expect(agent.error, isNull);
          debugPrint('Reopened ${input.last.runtimeType} chat');
        }
      }
      expect(history.warning, isNull);
      final restored = ChatHistory(disk);
      await restored.load();
      expect(restored.warning, isNull);
      expect(restored.chats.length, fixtures.isEmpty ? 2 : 4);
      expect(
        (await restored.messages(id)).last.text.toLowerCase(),
        contains('indigo'),
      );
      restored.dispose();
      debugPrint('Reloaded saved chats from disk');
      await models.unload();
      await agent.ready;
      expect(agent.state, AgentState.init);
      debugPrint('Worker shut down');
      expect(agent.error, isNull);
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );

  testWidgets(
    'the chat UI can select a CPU model, send, and reopen its reply',
    (tester) async {
      final storage = MemoryStorage()
        ..paths['models/${model.fileName}'] = importedPath;
      resetPreferences();
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MainApp(storage: storage));
      await tester.pumpAndSettle();
      final chat = tester.widget<ChatBox>(find.byType(ChatBox)).agent;
      Future<void> settleWorker() async {
        // Let the real background isolate run between simulated Flutter frames.
        final time = Stopwatch()..start();
        while (chat.busy && time.elapsed < const Duration(minutes: 2)) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 80)),
          );
          await tester.pump(const Duration(milliseconds: 80));
        }
        expect(chat.busy, isFalse);
        expect(chat.error, isNull);
        await tester.pumpAndSettle();
      }

      await tester.enterText(
        find.byType(TextField),
        'What is 2 plus 3? Reply in digits only.',
      );
      await tester.pump();
      await tester.tap(find.text('Choose model'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use model'));
      await tester.pump();
      await settleWorker();
      expect(chat.state, AgentState.standby);
      await tester.tap(find.byTooltip('Send message'));
      await tester.pump();
      await settleWorker();
      expect(chat.messages.last.text, contains('5'));
      expect(find.byType(MessageBubble), findsNWidgets(2));
      await tester.tap(find.text('New chat').first);
      await tester.pump();
      await settleWorker();
      expect(find.text('How can I help?'), findsOneWidget);
      await tester.tap(find.text(chat.history.chats.single.title));
      await tester.pump();
      await settleWorker();
      expect(find.byType(MessageBubble), findsNWidgets(2));
      // Unload completes only when the background isolate exits. Pump the
      // test clock while it is pending just as for model creation and reset.
      final unloading = chat.unloadModel();
      await tester.pump();
      await settleWorker();
      await unloading;
      expect(chat.state, AgentState.init);
      await tester.pumpWidget(const SizedBox());
      storage.dispose();
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
