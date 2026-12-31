import 'dart:async';
import 'dart:typed_data';

import 'package:agentic/agent/agent.dart';
import 'package:agentic/agent/config.dart';
import 'package:agentic/agent/event.dart';
import 'package:agentic/model/catalog.dart';
import 'package:agentic/services/agent.dart';
import 'package:agentic/services/agent/engine_session.dart';
import 'package:agentic/services/history.dart';
import 'package:agentic/services/model.dart';
import 'package:agentic/services/preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litertlm/litertlm.dart' hide ModelInfo;
import 'package:agentic/model/appearance.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'preview.dart';
import 'support.dart';

class TestAgent implements Agent {
  TestAgent(this.current);
  AgentConfig current;
  int resets = 0;
  bool disposed = false;
  bool fail = false;
  bool ignoreStop = false;
  Completer<void>? initializing;
  StreamController<Message>? prompt;
  Message? last;

  @override
  Future<void> initialize() async {
    if (fail) throw StateError('Cannot initialize');
    await initializing?.future;
  }

  @override
  Future<void> reset(AgentConfig config) async {
    resets++;
    current = config;
  }

  @override
  Stream<Message> sendMessage(Message message) {
    last = message;
    prompt = StreamController<Message>();
    return prompt!.stream;
  }

  void complete(String reply) {
    prompt!
      ..add(Message.modelText(reply))
      ..add(Message.model(finishReason: 'stop'))
      ..close();
  }

  @override
  Future<void> cancel() async {
    if (ignoreStop) return;
    prompt!.addError(StateError('Generation cancelled'));
    await prompt!.close();
  }

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

void main() {
  late MemoryStorage storage;
  late ModelService models;
  late ChatHistory history;
  late Preferences prefs;
  late AgentService service;
  late TestAgent engine;
  late List<TestAgent> engines;

  setUp(() async {
    resetPreferences();
    storage = MemoryStorage();
    final store = SharedPreferencesAsync();
    models = PreviewModels(storage, store);
    prefs = Preferences(store, key: 'preview.settings');
    history = ChatHistory(storage, category: 'preview-chats');
    await Future.wait([models.load(), prefs.load(), history.load()]);
    engines = [];
    service = AgentService(
      models: models,
      preferences: prefs,
      history: history,
      createAgent: (config) {
        engine = TestAgent(config);
        engines.add(engine);
        return engine;
      },
    );
    await service.ready;
  });

  tearDown(() {
    service.dispose();
    history.dispose();
    models.dispose();
    prefs.dispose();
    storage.dispose();
  });

  Future<void> exchange(String prompt, String reply) async {
    final done = service.send(Message.user(prompt));
    engine.complete(reply);
    await done;
  }

  AgentService withDeadlines(
    List<TestAgent> attempts, {
    Completer<void>? initializing,
  }) {
    final session = AgentService(
      models: models,
      preferences: prefs,
      history: history,
      timeouts: const EngineTimeouts(
        stop: Duration(seconds: 1),
        silence: Duration(seconds: 4),
        preparation: Duration(seconds: 10),
      ),
      createAgent: (config) {
        final attempt = TestAgent(config);
        if (attempts.isEmpty) attempt.initializing = initializing;
        attempts.add(attempt);
        return attempt;
      },
    );
    addTearDown(session.dispose);
    return session;
  }

  testWidgets('a stuck Stop retires the worker, preserving text for recovery', (
    tester,
  ) async {
    final attempts = <TestAgent>[];
    final session = withDeadlines(attempts);
    await tester.pump();
    final first = attempts.single..ignoreStop = true;
    final turn = session.send(Message.user('Question'));
    first.prompt!.add(Message.modelText('Partial'));
    await tester.pump();
    await session.stop();
    expect(session.state, AgentState.stopping);
    await tester.pump(const Duration(seconds: 2));
    await turn;
    expect(session.state, AgentState.init);
    expect(session.canReload, isTrue);
    expect(session.messages.last.status, MessageStatus.stopped);
    expect(session.messages.last.text, 'Partial');
    expect(first.disposed, isTrue);
    expect(session.error, contains('stopping'));
    await session.retryInitialization();
    expect(session.state, AgentState.standby);
    expect(attempts.length, 2);
    first.complete('Late reply');
    await tester.pump();
    expect(session.messages.last.text, 'Partial');
    expect(attempts.last.current.initialMessages.last.text, 'Partial');
  });

  testWidgets(
    'a response deadline measures silence, not total generation time',
    (tester) async {
      final attempts = <TestAgent>[];
      final session = withDeadlines(attempts);
      await tester.pump();
      final worker = attempts.single;
      final turn = session.send(Message.user('Long answer'));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(seconds: 3));
        worker.prompt!.add(Message.modelText('$i'));
        await tester.pump();
        expect(session.state, AgentState.inferencing);
      }
      await tester.pump(const Duration(seconds: 5));
      await turn;
      expect(session.busy, isFalse);
      expect(session.messages.last.text, '0123');
      expect(session.messages.last.status, MessageStatus.interrupted);
      expect(session.canReload, isTrue);
      expect(worker.disposed, isTrue);
    },
  );

  testWidgets(
    'late initialization never replaces or disposes the replacement engine',
    (tester) async {
      final attempts = <TestAgent>[];
      final delayed = Completer<void>();
      final session = withDeadlines(attempts, initializing: delayed);
      await tester.pump();
      expect(session.state, AgentState.preparing);
      await tester.pump(const Duration(seconds: 11));
      expect(session.canReload, isTrue);
      expect(attempts.single.disposed, isFalse);
      await session.retryInitialization();
      expect(session.state, AgentState.standby);
      delayed.complete();
      await tester.pump();
      expect(attempts.first.disposed, isTrue);
      expect(attempts.last.disposed, isFalse);
      expect(session.error, isNull);
    },
  );

  testWidgets(
    'token bursts coalesce but the final answer retains every chunk',
    (tester) async {
      final attempts = <TestAgent>[];
      final session = withDeadlines(attempts);
      await tester.pump();
      var updates = 0;
      session.streaming.addListener(() => updates++);
      final turn = session.send(Message.user('Burst'));
      final worker = attempts.single;
      for (var i = 0; i < 500; i++) {
        worker.prompt!.add(Message.modelText('x'));
      }
      await tester.pump();
      expect(session.streaming.value!.text, 'x');
      expect(updates, 1);
      await tester.pump(const Duration(milliseconds: 33));
      expect(session.streaming.value!.text, 'x' * 500);
      expect(updates, 2);
      worker.complete('!');
      await tester.pump();
      await turn;
      expect(session.messages.last.text, '${'x' * 500}!');
      expect(session.streaming.value, isNull);
    },
  );

  test('deleting an active chat blocks only the mutation window and recovers from errors', () async {
    await exchange('Question', 'Answer');
    final id = service.chatId!;
    storage.failDeletes = true;
    await expectLater(service.deleteChat(id), throwsStateError);
    expect(service.state, AgentState.standby);
    expect(service.messages.last.text, 'Answer');
    expect(service.chatId, id);

    storage.failDeletes = false;
    final gate = storage.deleteGate = Completer<void>();
    var closed = false;
    final deleting = service.deleteChat(id, onClosed: () => closed = true);
    expect(
      service.submit(text: 'Prevent resurrection', photos: []),
      Submission.busy,
    );
    expect(closed, isFalse);
    gate.complete();
    await deleting;
    expect(closed, isTrue);
    expect(service.chatId, isNull);
    expect(storage.documents, isEmpty);
    expect(history.chats, isEmpty);
    expect(service.messages, isEmpty);
    expect(engine.current.initialMessages, isEmpty);
    await exchange('Fresh', 'New answer');
    expect(service.chatId, isNot(id));
  });

  test('a partial answer at the context limit stays marked after reopening and copying', () async {
    final done = service.send(Message.user('A long question'));
    engine.prompt!
      ..add(Message.modelText('Partial answer'))
      ..add(Message.model(finishReason: 'max_tokens'))
      ..close();
    await done;
    final id = service.chatId!;
    await service.openChat(null);
    await service.openChat(id);
    expect(service.messages.last.text, 'Partial answer');
    expect(service.messages.last.status, MessageStatus.limit);
    final copy = await history.markdown(history.byId(id)!);
    expect(copy, contains('Partial answer\n\n[Chat context limit reached]'));
  });

  test('metadata ends a turn and tool results separate rounds', () {
    final buffer = ResponseBuffer();
    expect(buffer.add(Message.modelText('Hello ')), isEmpty);
    expect(
      buffer.add(
        Message.model(
          contents: Contents.text('there'),
          channels: {'analysis': 'a'},
          toolCalls: [const ToolCall(name: 'x', arguments: {})],
        ),
      ),
      isEmpty,
    );
    expect(
      buffer.add(
        Message.model(
          channels: {'analysis': 'b'},
          toolCalls: [const ToolCall(name: 'y', arguments: {})],
        ),
      ),
      isEmpty,
    );
    expect(buffer.partial!.text, 'Hello there');
    expect(buffer.partial!.channels['analysis'], 'ab');
    final tools = buffer
        .add(
          Message.tool(
            Contents.single(Content.toolResponse(name: 'x', response: 'ok')),
          ),
        )
        .toList();
    expect(tools.first.toolCalls.map((c) => c.name), ['x', 'y']);
    expect(tools.last.role, Role.tool);
    expect(buffer.add(Message.modelText('answer')), isEmpty);
    final end = buffer
        .add(
          Message.model(
            finishReason: 'stop',
            executorStats: const ExecutorStats(moduleName: 'test'),
          ),
        )
        .single;
    expect(end.text, 'answer');
    expect(end.executorStats?.moduleName, 'test');
    expect(buffer.partial, isNull);
  });

  test(
    'stream, stop, retry, switch and restore without reloading weights',
    () async {
      await exchange('Plan a trip', 'Visit Kyoto.');
      final first = service.chatId!;
      final turn = service.send(Message.user('When?'));
      engine.prompt!.add(Message.modelText('In'));
      await Future<void>.delayed(Duration.zero);
      expect(service.streaming.value?.text, 'In');
      await service.send(Message.user('ignored'));
      expect(engine.last!.text, 'When?');
      await service.stop();
      await turn;
      expect(service.error, isNull);
      expect(service.messages.last.status, MessageStatus.stopped);
      expect(engine.current.initialMessages.last.text, 'In');

      final retry = service.retry();
      await Future<void>.delayed(Duration.zero);
      expect(engine.current.initialMessages.map((m) => m.text), [
        'Plan a trip',
        'Visit Kyoto.',
      ]);
      engine.complete('In April');
      await retry;
      expect(service.messages.length, 4);
      expect(service.messages.last.text, 'In April');
      await service.openChat(null);
      expect(engine.current.initialMessages, isEmpty);
      await exchange('New thread', 'A different chat');
      await service.openChat(first);
      expect(engines, hasLength(1));
      expect(service.messages.last.text, 'In April');
      expect(engine.current.initialMessages.last.text, 'In April');
      expect(history.chats, hasLength(2));
    },
  );

  test(
    'failure before first chunk is recoverable and skips unmatched user turn',
    () async {
      final turn = service.send(Message.user('Failed'));
      engine.prompt!.addError(StateError('No memory'));
      await engine.prompt!.close();
      await turn;
      expect(service.state, AgentState.standby);
      expect(service.error, contains('No memory'));
      expect(engine.current.initialMessages, isEmpty);
      await exchange('Next', 'Works');
      expect(service.error, isNull);
      expect(service.messages.last.text, 'Works');
    },
  );

  test('temporary sessions skip disk and mock storage is isolated', () async {
    service.toggleTemporary();
    await exchange('private', 'reply');
    expect(storage.documents, isEmpty);
    await service.openChat(null);
    expect(service.temporary, isFalse);
    await exchange('saved', 'reply');
    final real = ChatHistory(storage);
    await real.load();
    expect(real.chats, isEmpty);
    real.dispose();
  });

  test(
    'a cancelled or failed retry keeps the saved answer and engine context',
    () async {
      await exchange('What time?', 'Noon.');
      final id = service.chatId!;
      for (final stop in [true, false]) {
        final retry = service.retry();
        await Future<void>.delayed(Duration.zero);
        engine.prompt!.add(Message.modelText('Partial'));
        expect((await history.messages(id)).last.text, 'Noon.');
        if (stop) {
          await service.stop();
        } else {
          engine.prompt!.addError(StateError('model error'));
          await engine.prompt!.close();
        }
        await retry;
        expect(service.messages.last.text, 'Noon.');
        expect(engine.current.initialMessages.last.text, 'Noon.');
        final reopened = ChatHistory(storage, category: 'preview-chats');
        await reopened.load();
        expect((await reopened.messages(id)).last.text, 'Noon.');
        reopened.dispose();
      }
      final retry = service.retry();
      await Future<void>.delayed(Duration.zero);
      engine.complete('Midday.');
      await retry;
      expect((await history.messages(id)).last.text, 'Midday.');
    },
  );

  test('a tab closed mid-stream leaves a recoverable prompt and a finished turn replaces it', () async {
    final turn = service.send(Message.user('Recover this prompt'));
    await Future<void>.delayed(Duration.zero);
    final restored = ChatHistory(storage, category: 'preview-chats');
    addTearDown(restored.dispose);
    await restored.load();
    final id = restored.chats.single.id;
    final pending = await restored.messages(id);
    expect(pending.first.text, 'Recover this prompt');
    expect(pending.last.finishReason, 'error');
    engine.complete('Saved reply');
    await turn;
    final complete = await restored.messages(id);
    expect(complete, hasLength(2));
    expect(complete.last.text, 'Saved reply');
    expect(complete.last.finishReason, 'stop');
  });

  test(
    'failed initialization disposes the worker and allows a fresh retry',
    () async {
      final attempts = <TestAgent>[];
      final another = AgentService(
        models: models,
        preferences: prefs,
        history: history,
        createAgent: (config) {
          final attempt = TestAgent(config)..fail = attempts.isEmpty;
          attempts.add(attempt);
          return attempt;
        },
      );
      addTearDown(another.dispose);
      await another.ready;
      expect(another.state, AgentState.init);
      expect(another.error, contains('Cannot initialize'));
      expect(attempts.single.disposed, isTrue);
      await another.reload();
      expect(another.state, AgentState.standby);
      expect(another.error, isNull);
      expect(attempts, hasLength(2));
    },
  );

  test(
    'an in-flight generation defers settings until the response has finished',
    () async {
      final turn = service.send(Message.user('Use previous instructions'));
      expect(await service.openChat(null), isFalse);
      await prefs.save(
        theme: AppearanceMode.light,
        instruction: 'New instructions',
        maxTokens: null,
        sendOnEnter: true,
      );
      expect(engine.resets, 0);
      engine.complete('I finished');
      await turn;
      await service.ready;
      expect(engine.resets, 1);
      expect(engine.current.initialMessages.last.text, 'I finished');
      expect(engine.current.systemInstruction, 'New instructions');
    },
  );

  test('open only the selected model and release its path when switching or unloading', () async {
    final shared = SharedPreferencesAsync();
    final hardware = ModelService(storage, shared);
    addTearDown(hardware.dispose);
    final first = hardware.models.first;
    final second = hardware.models[1];
    for (final model in [first, second]) {
      storage.paths['models/${model.fileName}'] = model.fileName;
    }
    await shared.setString('model', ModelPreference.defaults(first).toJson());
    await hardware.load();
    expect(hardware.isModelReady(first), isTrue);
    expect(hardware.isModelReady(second), isTrue);
    if (!hardware.available) {
      expect(storage.opened, isEmpty);
      expect(hardware.config, isNull);
      return;
    }
    expect(storage.opened, ['models/${first.fileName}']);
    await hardware.savePreference(ModelPreference.defaults(second));
    expect(hardware.config?.modelPath, second.fileName);
    expect(storage.released, ['models/${first.fileName}']);
    await expectLater(hardware.deleteModel(second), throwsStateError);
    await hardware.unload();
    expect(hardware.config, isNull);
    expect(storage.released.last, 'models/${second.fileName}');
    await hardware.deleteModel(second);
    expect(hardware.isModelReady(second), isFalse);
    expect(hardware.isModelReady(first), isTrue);
  });

  test(
    'history retains media and metadata, search, pin, rename and delete',
    () async {
      final id = ChatHistory.newId();
      final media = Uint8List.fromList([1, 2, 3]);
      await history.save(id, [
        Message.userContents(
          Contents([Content.imageBytes(media), Content.audioBytes(media)]),
        ),
        Message.model(
          contents: Contents.text('Daffodils'),
          finishReason: 'stop',
        ),
      ]);
      await history.update(id, title: 'Spring', pinned: true);
      final restored = ChatHistory(storage, category: 'preview-chats');
      await restored.load();
      final summary = restored.chats.single;
      expect(summary.title, 'Spring');
      expect(summary.pinned, isTrue);
      expect(summary.matches('DAFFODIL'), isTrue);
      expect(summary.excerpt('daffodil'), 'Daffodils');
      expect(summary.excerpt('Spring'), isNull);
      final messages = await restored.messages(id);
      expect(
        (messages.first.contents.values.first as ImageBytesContent).bytes,
        media,
      );
      expect(
        (messages.first.contents.values.last as AudioBytesContent).bytes,
        media,
      );
      expect(messages.last.finishReason, 'stop');
      await restored.delete(id);
      expect(storage.documents, isEmpty);
      restored.dispose();
    },
  );

  test('a damaged entry does not block healthy chats, failed writes stay in memory', () async {
    storage.documents['preview-chats/bad.json'] = '{';
    await history.load();
    expect(history.warning, isNotNull);
    storage.failWrites = true;
    await exchange('Keep this', 'Visible');
    final id = service.chatId!;
    expect(history.isUnsaved(id), isTrue);
    await service.openChat(null);
    await service.openChat(id);
    expect(service.messages.last.text, 'Visible');
  });

  test('appearance changes leave the conversation live, instruction changes reset just the conversation', () async {
    await prefs.setTheme(AppearanceMode.dark);
    expect(engine.resets, 0);
    await prefs.save(
      theme: AppearanceMode.dark,
      instruction: 'Keep it brief.',
      maxTokens: 256,
      sendOnEnter: false,
    );
    await service.ready;
    expect(engine.resets, 1);
    expect(engine.current.systemInstruction, 'Keep it brief.');
    expect(engine.current.maxOutputTokens, 256);
    expect(engines.length, 1);
  });

  test(
    'saved models are validated and uninstalled models do not activate',
    () async {
      expect(
        ModelPreference.fromJson('{"model":"gone"}', ModelCatalog.models),
        isNull,
      );
      final model = ModelCatalog.models.first;
      final setup = ModelPreference.fromJson(
        '{"model":"${model.id}","backend":"unknown","audioBackend":"bogus"}',
        ModelCatalog.models,
      )!;
      expect(setup.backend, model.backends.first);
      expect(setup.audioBackend, isNull);
      expect(
        ModelCatalog.models.every((m) => m.downloadUrl.contains('/resolve/')),
        isTrue,
      );
      final stored = SharedPreferencesAsync();
      await stored.setString('model', setup.toJson());
      final hardware = ModelService(storage, stored);
      await hardware.load();
      expect(hardware.config, isNull);
      hardware.dispose();
    },
  );
}
