import 'package:litertlm/litertlm.dart';

import '../model/catalog.dart' show Processor;
import 'config.dart';
import 'toolbox.dart';

abstract interface class Agent {
  Future<void> initialize();
  Future<void> reset(AgentConfig config);
  Stream<Message> sendMessage(Message message);
  Future<void> cancel();
  Future<void> dispose();

  factory Agent.create(AgentConfig config) => LiteRtLmAgent(config);
}

class LiteRtLmAgent implements Agent {
  LiteRtLmAgent(AgentConfig config, {this.toolBox = const ToolBox()})
    : _initial = config,
      _engine = Engine(
        engineConfig: EngineConfig(
          modelPath: config.model.modelPath,
          backend: _backend(config.model.backend),
          visionBackend: _backend(config.model.visionBackend),
          audioBackend: _backend(config.model.audioBackend),
        ),
      );

  static Backend? _backend(Processor? processor) => switch (processor) {
    Processor.cpu => const Backend.cpu(),
    Processor.gpu => const Backend.gpu(),
    Processor.npu => const Backend.npu(),
    null => null,
  };

  final ToolBox toolBox;
  final Engine _engine;
  AgentConfig? _initial;
  Conversation? _conversation;

  @override
  Future<void> initialize() async {
    await _engine.initialize();
    await reset(_initial!);
    // The first conversation may contain large media attachments.
    _initial = null;
  }

  @override
  Future<void> reset(AgentConfig config) async {
    // A cancelled conversation cannot be reused. Keep the expensive engine
    // alive and create a new handle from the visible chat instead.
    await _conversation?.dispose();
    _conversation = null;
    final instruction = config.systemInstruction.trim();
    _conversation = await _engine.createConversation(
      ConversationConfig(
        systemMessage: instruction.isEmpty ? null : Message.system(instruction),
        initialMessages: config.initialMessages,
        maxOutputTokens: config.maxOutputTokens,
        tools: toolBox.tools,
      ),
    );
  }

  @override
  Stream<Message> sendMessage(Message message) =>
      _conversation!.sendMessageStream(message);

  @override
  Future<void> cancel() async {
    await _conversation?.cancel();
  }

  @override
  Future<void> dispose() async {
    try {
      await _conversation?.dispose();
    } finally {
      _conversation = null;
      await _engine.dispose();
    }
  }
}
