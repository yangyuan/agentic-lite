import 'package:flutter/foundation.dart';

import '../model/chat_summary.dart';

export '../model/chat_summary.dart';

enum SaveState { saved, saving, failed, conflict }

abstract interface class ChatIndex implements Listenable {
  bool get loading;
  String? get warning;
  void dismissWarning();
  List<ChatSummary> get chats;
  ChatSummary? byId(String? id);
  SaveState status(String? id);
  bool isUnsaved(String id);
  Future<String> markdown(ChatSummary chat);
  Future<void> update(String id, {String? title, bool? pinned});
}
