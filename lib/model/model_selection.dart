import 'dart:convert';

import 'catalog.dart';

class ModelPreference {
  const ModelPreference({
    required this.model,
    required this.backend,
    this.visionBackend,
    this.audioBackend,
  });

  final ModelInfo model;
  final Processor backend;
  final Processor? visionBackend;
  final Processor? audioBackend;

  factory ModelPreference.defaults(ModelInfo model) => ModelPreference(
    model: model,
    backend: model.backends.first,
    visionBackend: model.visionBackends.firstOrNull,
    audioBackend: model.audioBackends.firstOrNull,
  );

  String toJson() => jsonEncode({
    'model': model.id,
    'backend': backend.name,
    'visionBackend': visionBackend?.name,
    'audioBackend': audioBackend?.name,
  });

  static ModelPreference? fromJson(String raw, List<ModelInfo> models) {
    final setup = jsonDecode(raw);
    if (setup is! Map) return null;
    final model = models.where((m) => m.id == setup['model']).firstOrNull;
    if (model == null) return null;
    Processor? selected(String key, List<Processor> backends) =>
        backends.where((b) => b.name == setup[key]).firstOrNull;
    return ModelPreference(
      model: model,
      backend: selected('backend', model.backends) ?? model.backends.first,
      visionBackend: selected('visionBackend', model.visionBackends),
      audioBackend: selected('audioBackend', model.audioBackends),
    );
  }
}
