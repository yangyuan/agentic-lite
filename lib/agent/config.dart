import 'package:litertlm/litertlm.dart';

import '../model/catalog.dart' show Processor;

/// Only a change in these settings requires reloading the model weights.
typedef ModelConfig = ({
  String modelPath,
  Processor backend,
  Processor? visionBackend,
  Processor? audioBackend,
});

final class AgentConfig {
  const AgentConfig({
    required this.model,
    this.systemInstruction = '',
    this.maxOutputTokens,
    this.initialMessages = const [],
  });

  final ModelConfig model;
  final String systemInstruction;
  final int? maxOutputTokens;
  final List<Message> initialMessages;
}
