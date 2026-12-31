import 'package:flutter/foundation.dart';

import '../model/attachments.dart';
import '../model/catalog.dart';
import '../model/chat_message.dart';
import '../model/model_selection.dart';
import 'chat_index.dart';
import 'model_library.dart';
import 'user_settings.dart';

enum AgentState {
  restoring,
  init,
  changingChat,
  preparing,
  standby,
  inferencing,
  stopping,
}

enum Submission {
  accepted,
  empty,
  busy,
  chooseModel,
  unsupportedImage,
  unsupportedAudio,
}

/// The workspace observes session changes and the streaming answer separately.
/// Commands accept only app values. No engine, storage or plugin types escape.
abstract interface class ChatSession implements Listenable {
  ModelLibrary get models;
  ChatIndex get history;
  UserSettings get preferences;
  List<ChatMessage> get messages;
  ValueListenable<ChatMessage?> get streaming;
  AgentState get state;
  String? get error;
  String? get chatId;
  bool get temporary;
  bool get generating;
  bool get busy;
  bool get canReload;

  void toggleTemporary();
  void dismissError();
  Future<bool> openChat(String? id, {VoidCallback? onOpened});
  Future<void> deleteChat(String id, {VoidCallback? onClosed});
  Submission submit({
    required String text,
    required List<PhotoAttachment> photos,
    AudioAttachment? audio,
  });
  Future<void> retry();
  Future<void> recoverSave();
  Future<void> stop();
  Future<void> retryInitialization();

  Future<void> useModel(ModelPreference choice);
  Future<void> unloadModel();
  Future<void> removeModel(ModelInfo model);
}
