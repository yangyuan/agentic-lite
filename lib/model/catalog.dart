import 'package:flutter/foundation.dart';

import 'model_file.dart';

enum Processor { cpu, gpu, npu }

class ModelCatalog {
  const ModelCatalog();

  static const models = [
    ModelInfo(
      id: 'gemma-4-E2B-it',
      provider: 'Google',
      name: 'Gemma 4 E2B IT',
      file: ModelFile(
        repository: 'litert-community/gemma-4-E2B-it-litert-lm',
        revision: 'c6a1202a829ddd234650c1adaebfa7215c935c8b',
        name: 'gemma-4-E2B-it.litertlm',
        bytes: 2481831936,
        sha256:
            '3bbd6af6e175fec302cf1a0ebbbf13a0dd15a446215e20abec980042d9f27415',
      ),
      platforms: ['mobile', 'desktop', 'web'],
      backends: kIsWeb
          ? [Processor.gpu]
          : [Processor.cpu, Processor.gpu, Processor.npu],
      visionBackends: kIsWeb ? [Processor.gpu] : [Processor.cpu, Processor.gpu],
      audioBackends: [Processor.cpu],
    ),
    ModelInfo(
      id: 'gemma-4-E2B-it-web',
      provider: 'Google',
      name: 'Gemma 4 E2B IT (Web)',
      file: ModelFile(
        repository: 'litert-community/gemma-4-E2B-it-litert-lm',
        revision: 'c6a1202a829ddd234650c1adaebfa7215c935c8b',
        name: 'gemma-4-E2B-it-web.litertlm',
        bytes: 2008432640,
        sha256:
            '3a08e8d94e23b814ae5414469c370c503813949acb8ceaa17e4ebf8a35af35b5',
      ),
      platforms: ['mobile', 'desktop', 'web'],
      backends: [Processor.gpu],
      visionBackends: [],
      audioBackends: [],
    ),
    ModelInfo(
      id: 'gemma-4-E4B-it',
      provider: 'Google',
      name: 'Gemma 4 E4B IT',
      file: ModelFile(
        repository: 'litert-community/gemma-4-E4B-it-litert-lm',
        revision: 'b36a48015f01c40eb6f973fc4dd3b7e67d1f734e',
        name: 'gemma-4-E4B-it.litertlm',
        bytes: 3486040064,
        sha256:
            '5fe10535721076d52470ace26f54952b1648fbbaf5e56f707e5432a74dc5bd1d',
      ),
      platforms: ['mobile', 'desktop'],
      backends: [Processor.cpu, Processor.gpu, Processor.npu],
      visionBackends: [Processor.cpu, Processor.gpu],
      audioBackends: [Processor.cpu],
    ),
    ModelInfo(
      id: 'gemma-4-E4B-it-web',
      provider: 'Google',
      name: 'Gemma 4 E4B IT (Web)',
      file: ModelFile(
        repository: 'litert-community/gemma-4-E4B-it-litert-lm',
        revision: 'b36a48015f01c40eb6f973fc4dd3b7e67d1f734e',
        name: 'gemma-4-E4B-it-web.litertlm',
        bytes: 2969059328,
        sha256:
            '3904d826d5dddd25ea173e85204caec09e68ba038116e9b992b69cbdc94f57a0',
      ),
      platforms: ['mobile', 'desktop', 'web'],
      backends: [Processor.gpu],
      visionBackends: [],
      audioBackends: [],
    ),
    ModelInfo(
      id: 'gemma-4-12B-it',
      provider: 'Google',
      name: 'Gemma 4 12B IT',
      file: ModelFile(
        repository: 'litert-community/gemma-4-12B-it-litert-lm',
        revision: 'df3ff553432f708b7a32cf47246e275a5a7274a8',
        name: 'gemma-4-12B-it.litertlm',
        bytes: 6883278368,
        sha256:
            '58fd31b778ca2c21c80d634fb34fc5a89d11d563a38dfd3cbf1b40dbf252a8b6',
      ),
      platforms: ['desktop'],
      backends: [Processor.gpu],
      visionBackends: [Processor.gpu],
      audioBackends: [Processor.cpu, Processor.gpu],
    ),
  ];

  List<ModelInfo> get availableModels {
    final offered = models.where(
      (model) => model.platforms.contains(_currentPlatform),
    );
    if (!kIsWeb) return offered.toList();
    // Prefer smaller, WebGPU-specific models before multimodal variants.
    return [
      ...offered.where((m) => m.webOptimized),
      ...offered.where((m) => !m.webOptimized),
    ];
  }

  ModelInfo get defaultModel => availableModels.first;

  String get _currentPlatform {
    if (kIsWeb) return 'web';
    return switch (defaultTargetPlatform) {
      TargetPlatform.android ||
      TargetPlatform.iOS ||
      TargetPlatform.fuchsia => 'mobile',
      TargetPlatform.linux ||
      TargetPlatform.macOS ||
      TargetPlatform.windows => 'desktop',
    };
  }
}

class ModelInfo {
  const ModelInfo({
    required this.id,
    required this.provider,
    required this.name,
    required this.file,
    required this.platforms,
    required this.backends,
    required this._visionBackends,
    required this.audioBackends,
  });

  final String id;
  final String provider;
  final String name;
  final ModelFile? file;
  String get fileName => file?.name ?? '';
  String get size =>
      file == null ? '' : '${(file!.bytes / 1000000000).toStringAsFixed(2)} GB';
  String get downloadUrl => file?.url ?? '';
  final List<String> platforms;
  final List<Processor> backends;
  final List<Processor> _visionBackends;
  final List<Processor> audioBackends;

  bool get webOptimized => fileName.endsWith('-web.litertlm');

  List<Processor> get visionBackends {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS)) {
      return _visionBackends;
    }

    return [
      for (final backend in _visionBackends)
        if (backend != Processor.gpu) backend,
    ];
  }
}
