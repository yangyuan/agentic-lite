// The browser test runner resolves relative imports from test/. Keep the
// fixtures here so both the preview target and the tests use the same backend.
import 'package:agentic/agent/agent.dart';
import 'package:agentic/agent/config.dart';
import 'package:agentic/main.dart' show MainApp;
import 'package:agentic/model/catalog.dart';
import 'package:agentic/services/model.dart';
import 'package:agentic/services/sediment.dart';
import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:litertlm/litertlm.dart' hide ModelInfo;

MainApp previewApp({SedimentService? storage}) => MainApp(
  storage: storage,
  createModels: PreviewModels.new,
  createAgent: MockAgent.new,
  settingsKey: 'preview.settings',
  historyCategory: 'preview-chats',
);

class PreviewModels extends ModelService {
  PreviewModels(super.storage, super.preferences);

  static const _model = ModelInfo(
    id: 'preview',
    provider: 'Agentic Lite',
    name: 'UI preview',
    file: null,
    platforms: [],
    backends: [Processor.cpu],
    visionBackends: [Processor.cpu],
    audioBackends: [Processor.cpu],
  );

  @override
  bool get supportsManagement => false;

  @override
  String get readOnlyNotice => 'Sample replies · No model running';

  @override
  List<ModelInfo> get models => const [_model];

  @override
  final ModelPreference preference = ModelPreference.defaults(_model);

  @override
  bool isModelReady(ModelInfo model) => model == _model;

  @override
  ModelConfig get config => (
    modelPath: _model.id,
    backend: preference.backend,
    visionBackend: preference.visionBackend,
    audioBackend: preference.audioBackend,
  );

  @override
  Future<void> load() async {}
}

class MockAgent implements Agent {
  MockAgent(AgentConfig config) : _history = [...config.initialMessages];

  final List<Message> _history;
  bool _cancelled = false;

  @override
  Future<void> initialize() async {}

  @override
  Future<void> reset(AgentConfig config) async {
    _history
      ..clear()
      ..addAll(config.initialMessages);
    _cancelled = false;
  }

  @override
  Stream<Message> sendMessage(Message message) async* {
    final number = _history.where((m) => m.role == Role.user).length + 1;
    final prompt = message.text.trim();
    final excerpt = prompt.isEmpty
        ? 'an attachment'
        : prompt.characters.take(100).toString();
    final reply =
        '''
**Preview reply $number**

You sent “$excerpt”. This response is streamed by the mock backend.

- Stop a response or try it again.
- Open a new chat and come back to this one.

```dart
final turn = $number;
```''';
    for (final token in RegExp(r'\S+\s*').allMatches(reply)) {
      await Future<void>.delayed(const Duration(milliseconds: 45));
      if (_cancelled) return;
      yield Message.modelText(token.group(0)!);
    }
    _history.addAll([message, Message.modelText(reply)]);
    yield Message.model(finishReason: 'stop');
  }

  @override
  Future<void> cancel() async => _cancelled = true;

  @override
  Future<void> dispose() => cancel();
}
