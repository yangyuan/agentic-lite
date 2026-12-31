import 'package:flutter/foundation.dart';

import '../model/catalog.dart';
import '../model/model_selection.dart';
import '../model/model_transfer.dart';

/// Catalog and installation. The session coordinates activation and unloading.
abstract interface class ModelLibrary implements Listenable {
  List<ModelInfo> get models;
  bool get available;
  bool get supportsManagement;
  String? get readOnlyNotice;
  ModelPreference? get preference;
  ModelPreference get suggestedChoice;
  bool isModelReady(ModelInfo model);
  bool hasPartial(ModelInfo model);
  ModelTransfer? transfer(ModelInfo model);
  ModelTransfer? get activeTransfer;
  ModelInfo? get lastTransfer;
  String? error(ModelInfo model);
  Future<void> download(ModelInfo model);
  Future<void> chooseImport(ModelInfo model);
}
