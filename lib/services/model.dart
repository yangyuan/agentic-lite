import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../agent/config.dart';
import '../application/composer.dart';
import '../application/model_library.dart';
import '../model/catalog.dart';
import '../model/model_selection.dart';
import '../model/model_transfer.dart';
import 'attachment_picker.dart';
import 'device.dart' if (dart.library.js_interop) 'device_web.dart';
import 'sediment.dart';

export '../model/model_selection.dart';

const _modelPreferenceKey = 'model';

class ModelService extends ChangeNotifier implements ModelLibrary {
  ModelService(
    this._storage,
    this._preferences, {
    this._picker = const DeviceAttachmentPicker(),
  });

  final AttachmentPicker _picker;
  final SedimentService _storage;
  final SharedPreferencesAsync _preferences;
  final _installed = <String>{};
  final _partial = <String>{};
  String? _activePath;
  final _transfers = <String, TransportTask>{};
  final _errors = <String, String>{};
  bool _disposed = false;
  @override
  bool available = true;
  ModelPreference? _preference;
  ModelInfo? _lastTransfer;

  @override
  List<ModelInfo> get models => const ModelCatalog().availableModels;

  /// A fixed backend can explain why model management is unavailable.
  @override
  bool get supportsManagement => true;
  @override
  String? get readOnlyNotice => null;
  @override
  ModelPreference? get preference => _preference;
  @override
  bool isModelReady(ModelInfo model) => _installed.contains(model.id);
  @override
  bool hasPartial(ModelInfo model) => _partial.contains(model.id);
  @override
  ModelTransfer? transfer(ModelInfo model) => _transfers[model.id];
  @override
  ModelTransfer? get activeTransfer => _transfers.values.firstOrNull;
  @override
  ModelInfo? get lastTransfer => _lastTransfer;
  @override
  ModelPreference get suggestedChoice {
    if (_lastTransfer case final model?) return ModelPreference.defaults(model);
    return preference ??
        ModelPreference.defaults(
          models.where(isModelReady).firstOrNull ?? models.first,
        );
  }

  @override
  String? error(ModelInfo model) => _errors[model.id];

  ModelConfig? get config {
    final use = preference;
    if (use == null || !available) return null;
    final path = _activePath;
    if (path == null) return null;
    return (
      modelPath: path,
      backend: use.backend,
      visionBackend: use.visionBackend,
      audioBackend: use.audioBackend,
    );
  }

  static const _readTimeout = Duration(seconds: 20);

  Future<void> _probeDevice() async {
    available = await supportsInference();
  }

  Future<void> load() async {
    // Only apply a result received before its deadline. A late storage read
    // must not replace a model selected after a failed startup.
    final (_, files, raw) = await (
      _probeDevice(),
      _modelFiles(),
      _preferences.getString(_modelPreferenceKey),
    ).wait.timeout(_readTimeout);
    if (_disposed) return;
    for (final model in models) {
      if (files.contains(model.fileName)) {
        if (await _storage
            .hasExpectedSize(_resource(model), model.file!.bytes)
            .timeout(_readTimeout)) {
          _installed.add(model.id);
        } else {
          _errors[model.id] =
              'Stored file has the wrong size. Download or import it again.';
        }
      } else if (files.contains(_resource(model).partialName)) {
        _partial.add(model.id);
      }
    }
    if (raw != null) {
      try {
        final saved = ModelPreference.fromJson(raw, models);
        if (saved != null && isModelReady(saved.model)) {
          if (available) {
            _activePath = await _storage
                .pathFor(_resource(saved.model))
                .timeout(_readTimeout);
            if (_activePath == null) {
              _installed.remove(saved.model.id);
              return;
            }
          }
          _preference = saved;
        }
      } on FormatException {
        // An older or malformed preference should not lock out model setup.
      }
    }
  }

  Future<void> savePreference(ModelPreference preference) async {
    if (!supportsManagement) return;
    if (!isModelReady(preference.model)) {
      throw StateError('Download or import this model first.');
    }
    final resource = _resource(preference.model);
    final path =
        await _storage.hasExpectedSize(resource, preference.model.file!.bytes)
        ? await _storage.pathFor(resource)
        : null;
    if (path == null) {
      _installed.remove(preference.model.id);
      if (!_disposed) notifyListeners();
      throw StateError(
        'This model file is missing. Download or import it again.',
      );
    }
    final previous = _preference?.model;
    try {
      await _preferences.setString(_modelPreferenceKey, preference.toJson());
    } catch (_) {
      if (preference.model != previous) _storage.releasePath(resource);
      rethrow;
    }
    if (previous != null && previous != preference.model) {
      _storage.releasePath(_resource(previous));
    }
    _activePath = path;
    _preference = preference;
    _lastTransfer = null;
    if (!_disposed) notifyListeners();
  }

  Future<void> deleteModel(ModelInfo model) async {
    if (!supportsManagement) return;
    if (_transfers.containsKey(model.id)) {
      throw StateError('Stop the transfer before deleting this model.');
    }
    if (preference?.model == model) {
      throw StateError('Unload the model before deleting it.');
    }
    final resource = _resource(model);
    await _storage.withLock(
      resource,
      () => _storage.delete(resource),
      wait: false,
    );
    if (model == _lastTransfer) _lastTransfer = null;
    _installed.remove(model.id);
    _partial.remove(model.id);
    _errors.remove(model.id);
    if (!_disposed) notifyListeners();
  }

  Future<void> unload() async {
    if (!supportsManagement) return;
    await _preferences.remove(_modelPreferenceKey);
    if (_preference case final previous?) {
      _storage.releasePath(_resource(previous.model));
    }
    _activePath = null;
    _preference = null;
    if (!_disposed) notifyListeners();
  }

  @override
  Future<void> download(ModelInfo model) => _transfer(
    model,
    UriTransportTask(
      resource: _resource(model),
      expected: model.file,
      uri: Uri.parse(model.downloadUrl),
    ),
  );

  @override
  Future<void> chooseImport(ModelInfo model) async {
    if (!supportsManagement || !available || _disposed) return;
    final file = await _picker.pickModel(model.fileName);
    if (file == null || _disposed) return;
    // Transfers belong to the library and can outlive the selection dialog.
    unawaited(importFile(model, file.bytes, file.length));
  }

  Future<void> importFile(
    ModelInfo model,
    Stream<List<int>> stream,
    int size,
  ) => _transfer(
    model,
    StreamTransportTask(
      resource: _resource(model),
      expected: model.file,
      stream: stream,
      estimatedSize: size,
    ),
  );

  Future<void> _transfer(ModelInfo model, TransportTask task) async {
    if (!supportsManagement ||
        !available ||
        _transfers.containsKey(model.id) ||
        isModelReady(model)) {
      task.dispose();
      return;
    }
    _errors.remove(model.id);
    _lastTransfer = model;
    _transfers[model.id] = task;
    notifyListeners();
    try {
      await _storage.withLock(task.resource, () async {
        task.checkCancelled();
        switch (task) {
          case UriTransportTask():
            await _storage.transportFromInternet(task);
          case StreamTransportTask():
            task.checkedLength(task.estimatedSize);
            await _storage.transportFromStream(task);
        }
      }, wait: false);
      _installed.add(model.id);
      _partial.remove(model.id);
    } catch (error) {
      if (!task.cancelled) _errors[model.id] = '$error';
      if (task is UriTransportTask && !_disposed) {
        try {
          if ((await _modelFiles()).contains(task.resource.partialName)) {
            _partial.add(model.id);
          } else {
            _partial.remove(model.id);
          }
        } catch (_) {
          // Preserve the original transfer error when storage is unavailable.
        }
      }
    } finally {
      _transfers.remove(model.id);
      if (task.cancelled && _lastTransfer == model) _lastTransfer = null;
      task.dispose();
      if (!_disposed) notifyListeners();
    }
  }

  SedimentResource _resource(ModelInfo model) =>
      SedimentResource(category: 'models', name: model.fileName);

  Future<Set<String>> _modelFiles() async {
    final files = await _storage.listResources(
      category: 'models',
      includePartial: true,
    );
    return files.map((file) => file.name).toSet();
  }

  @override
  void dispose() {
    _disposed = true;
    if (_preference case final previous?) {
      _storage.releasePath(_resource(previous.model));
    }
    for (final transfer in _transfers.values) {
      transfer.cancel();
    }
    super.dispose();
  }
}
