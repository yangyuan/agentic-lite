import 'dart:async';
import 'dart:typed_data';

import 'package:agentic/services/agent.dart';
import 'package:agentic/services/chat_compose.dart';
import 'package:agentic/services/history.dart';
import 'package:agentic/services/preferences.dart';
import 'package:agentic/widgets/chat/composer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'preview.dart';
import 'support.dart';

class _Microphone extends Fake implements AudioRecorder {
  bool allowed = true;
  bool stopped = false;
  bool disposed = false;
  Completer<void>? starting;
  Completer<void>? stopping;
  Completer<void>? releasing;
  RecordConfig? config;

  @override
  Future<bool> hasPermission({bool request = true}) async => allowed;

  @override
  Future<Stream<Uint8List>> startStream(RecordConfig config) async {
    this.config = config;
    await starting?.future;
    return Stream.fromIterable([
      Uint8List.fromList([1, 2, 3, 4]),
      Uint8List.fromList([5, 6]),
    ]);
  }

  @override
  Future<String?> stop() async {
    stopped = true;
    await stopping?.future;
    return null;
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    await releasing?.future;
  }
}

void main() {
  late _Microphone mic;
  late ChatComposeService compose;

  setUp(() {
    mic = _Microphone();
    compose = ChatComposeService(recorder: mic);
  });

  tearDown(() => compose.dispose());

  test('recorded PCM is sent as mono 16 kHz WAV', () async {
    await compose.process(compose.startRecording);
    expect(compose.recording, isTrue);
    await Future<void>.delayed(Duration.zero);
    final voice = await compose.stopRecording();
    expect(compose.recording, isFalse);
    expect(mic.stopped, isTrue);
    expect(mic.config?.encoder, AudioEncoder.pcm16bits);
    expect(mic.config?.sampleRate, 16000);
    final data = voice!.bytes;
    final header = ByteData.sublistView(data);
    expect(String.fromCharCodes(data.take(4)), 'RIFF');
    expect(String.fromCharCodes(data.sublist(8, 12)), 'WAVE');
    expect(header.getUint16(22, Endian.little), 1);
    expect(header.getUint32(24, Endian.little), 16000);
    expect(header.getUint32(40, Endian.little), 6);
    expect(data.sublist(44), [1, 2, 3, 4, 5, 6]);
  });

  test(
    'refusing a permission and cancelling a recording release input',
    () async {
      mic.allowed = false;
      await expectLater(
        compose.process(compose.startRecording),
        throwsStateError,
      );
      expect(compose.processing, isFalse);
      expect(compose.recording, isFalse);
      mic.allowed = true;
      await compose.process(compose.startRecording);
      await compose.process(compose.cancelRecording);
      expect(compose.processing, isFalse);
      expect(compose.recording, isFalse);
      expect(await compose.stopRecording(), isNull);
    },
  );

  for (final starting in [true, false]) {
    testWidgets(
      'a stalled microphone ${starting ? 'start' : 'stop'} and disposal release the composer',
      (tester) async {
        final device = Completer<void>();
        mic.releasing = Completer<void>();
        if (starting) {
          mic.starting = device;
        } else {
          await compose.process(compose.startRecording);
          mic.stopping = device;
        }
        final action = starting
            ? compose.startRecording
            : compose.cancelRecording;
        final failure = expectLater(
          compose.process(action),
          throwsA(isA<TimeoutException>()),
        );
        await tester.pump();
        expect(compose.processing, isTrue);
        await tester.pump(const Duration(seconds: 11));
        expect(compose.processing, isFalse);
        expect(compose.recording, isFalse);
        expect(mic.disposed, isTrue);
        await failure;
        device.complete();
        mic.releasing!.complete();
        await tester.pump();
        expect(compose.recording, isFalse);
      },
    );
  }

  test('only one picker or microphone action runs at a time', () async {
    final pending = Completer<void>();
    final pick = compose.process(() => pending.future);
    await compose.process(compose.startRecording);
    expect(mic.config, isNull);
    expect(compose.processing, isTrue);
    pending.complete();
    await pick;
    expect(compose.processing, isFalse);
  });

  testWidgets('hiding the app ends recording and discards unsent audio', (
    tester,
  ) async {
    resetPreferences();
    final storage = MemoryStorage();
    final shared = SharedPreferencesAsync();
    final models = PreviewModels(storage, shared);
    await models.load();
    final preferences = Preferences(shared, key: 'preview.settings');
    final history = ChatHistory(storage, category: 'preview-chats');
    final agent = AgentService(
      models: models,
      createAgent: MockAgent.new,
      history: history,
      preferences: preferences,
    );
    await agent.ready;
    final text = TextEditingController();
    final focus = FocusNode();
    addTearDown(() {
      text.dispose();
      focus.dispose();
      agent.dispose();
      history.dispose();
      preferences.dispose();
      models.dispose();
      storage.dispose();
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 320,
            child: ChatBox(
              agent: agent,
              compose: compose,
              controller: text,
              focus: focus,
              onChooseModel: () {},
              compact: true,
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Record voice message'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Recording  0:02'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(compose.recording, isFalse);
    expect(compose.processing, isFalse);
    expect(mic.stopped, isTrue);
    expect(agent.messages, isEmpty);
    expect(find.byTooltip('Record voice message'), findsOneWidget);
  });
}
