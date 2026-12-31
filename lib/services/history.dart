import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:litertlm/litertlm.dart';

import '../application/chat_index.dart';
import '../model/chat_message.dart';
import 'chat_messages.dart';
import 'history/chat_repository.dart';
import 'sediment.dart';
import 'serial_executor.dart';

export '../application/chat_index.dart';

/// One ordered writer per chat. A slow write must not stall another chat.
/// The last committed header is also the rollback point for metadata edits.
final class _Entry {
  _Entry(this.summary, {this.committed});

  final writes = SerialExecutor();
  ChatSummary summary;
  SavedChat? committed;
  ChatRecord? pending;
  SaveState state = SaveState.saved;
  bool deleting = false;

  void ensureEditable() {
    if (deleting) throw StateError('This chat is being deleted.');
  }
}

class ChatHistory extends ChangeNotifier implements ChatIndex {
  static const _readTimeout = Duration(seconds: 20);

  ChatHistory(DocumentStore storage, {String category = 'chats'})
    : _repository = ChatRepository(storage, category);

  final ChatRepository _repository;
  final _entries = <String, _Entry>{};
  List<ChatSummary>? _sorted;
  String? _warning;
  bool _disposed = false;
  bool _loading = false;

  @override
  bool get loading => _loading;
  @override
  String? get warning => _warning;
  @override
  ChatSummary? byId(String? id) => _entries[id]?.summary;
  @override
  SaveState status(String? id) => _entries[id]?.state ?? SaveState.saved;
  @override
  bool isUnsaved(String id) =>
      status(id) == SaveState.failed || status(id) == SaveState.conflict;
  @override
  List<ChatSummary> get chats => _sorted ??= List.unmodifiable(
    _entries.values.map((entry) => entry.summary).toList()..sort((a, b) {
      if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
      return b.updated.compareTo(a.updated);
    }),
  );

  static String newId() => ChatRepository.newId();

  void _publish() {
    _sorted = null;
    if (!_disposed) notifyListeners();
  }

  void _accept(SavedChat file) {
    _entries[file.summary.id] = _Entry(file.summary, committed: file);
  }

  Future<void> load() async {
    if (_loading) return;
    _loading = true;
    _publish();
    try {
      final files = await _repository.ids().timeout(_readTimeout);
      final budget = Stopwatch()..start();
      final refresh = Stopwatch()..start();
      for (final id in files) {
        if (_disposed) return;
        try {
          final header = await _repository.summary(id).timeout(_readTimeout);
          // Indexing can overlap the first prompt or a local edit.
          if (header != null && !_entries.containsKey(id)) _accept(header);
        } on TimeoutException {
          // The storage provider is unresponsive. Don't wait for the same
          // deadline once per chat. Already indexed chats stay available.
          rethrow;
        } catch (_) {
          _warning = 'Some saved chats could not be opened.';
        }
        if (budget.elapsedMilliseconds >= 8) {
          if (refresh.elapsedMilliseconds >= 100) {
            _publish();
            refresh.reset();
          }
          await Future<void>.delayed(Duration.zero);
          budget.reset();
        }
      }
    } on TimeoutException {
      _warning = 'Chat storage is taking too long. Some chats may be missing.';
    } catch (_) {
      _warning =
          'Chat storage unavailable. New chats may only last for this session.';
    } finally {
      _loading = false;
      _publish();
    }
  }

  /// Only opening a conversation replaces the editor's revision. Copying
  /// a transcript never silently advances the write baseline.
  Future<List<Message>> open(String id) async {
    final entry = _entries[id];
    entry?.ensureEditable();
    if (entry?.pending case final pending?) return pending.messages;
    final snapshot = await _repository.open(id).timeout(_readTimeout);
    final current = _entries[id];
    if (current?.pending case final pending?) return pending.messages;
    if (entry != null && (current != entry || entry.deleting)) {
      throw StateError('This chat changed while it was opening.');
    }
    if (current == null || current.summary == current.committed?.summary) {
      _accept(snapshot.header);
      _publish();
    }
    return snapshot.messages;
  }

  Future<List<Message>> messages(String id) async =>
      _entries[id]?.pending?.messages ??
      (await _repository.open(id).timeout(_readTimeout)).messages;

  @override
  Future<String> markdown(ChatSummary chat) async => transcriptMarkdown(
    chat.title,
    (await messages(chat.id)).map(visibleMessage),
  );

  Future<void> save(String id, List<Message> messages) {
    if (messages.isEmpty) throw ArgumentError('Cannot save an empty chat.');
    final old = byId(id);
    final header = ChatSummary(
      id: id,
      title: old?.title ?? visibleMessage(messages.first).title,
      updated: DateTime.now().toUtc(),
      pinned: old?.pinned ?? false,
      searchText: messages.map((m) => m.text).join('\n'),
    );
    final entry = _entries.putIfAbsent(id, () => _Entry(header));
    return _save(entry, (
      summary: header,
      messages: List<Message>.unmodifiable(messages),
    ));
  }

  Future<void> _save(_Entry entry, ChatRecord record) {
    entry.ensureEditable();
    entry.summary = record.summary;
    entry.pending = record;
    entry.state = SaveState.saving;
    _publish();
    return entry.writes.run(() async {
      var state = SaveState.saved;
      try {
        final revision = await _repository.write(
          record,
          expected: entry.committed?.revision,
        );
        entry.committed = (summary: record.summary, revision: revision);
      } on ChatConflict {
        state = SaveState.conflict;
      } catch (_) {
        state = SaveState.failed;
      }
      // The checkpoint may finish after the final answer has been staged.
      if (entry.pending?.summary != record.summary) return;
      entry.state = state;
      if (state == SaveState.saved) entry.pending = null;
      _publish();
    });
  }

  Future<void> retrySave(String id) async {
    final entry = _entries[id];
    if (entry == null || entry.state != SaveState.failed) return;
    if (entry.pending case final pending?) await _save(entry, pending);
  }

  /// Explicitly fork a stale edit, leaving the other window's version intact.
  Future<String> saveCopy(String id) async {
    final entry = _entries[id];
    if (entry == null) return id;
    entry.ensureEditable();
    return entry.writes.run(() async {
      final pending = entry.pending;
      if (pending == null || entry.state != SaveState.conflict) return id;
      final copyId = newId();
      final header = ChatSummary(
        id: copyId,
        title: '${pending.summary.title} (copy)',
        updated: DateTime.now().toUtc(),
        pinned: false,
        searchText: pending.summary.searchText,
      );
      final original = await _repository.summary(id);
      final version = await _repository.write((
        summary: header,
        messages: pending.messages,
      ), expected: null);
      if (entry.pending?.summary == pending.summary) {
        _entries.remove(id);
        if (original != null) _accept(original);
      }
      _accept((summary: header, revision: version));
      _publish();
      return copyId;
    });
  }

  @override
  Future<void> update(String id, {String? title, bool? pinned}) async {
    final entry = _entries[id];
    if (entry == null) return;
    entry.ensureEditable();
    final header = entry.summary.copyWith(
      title: title?.trim().isNotEmpty == true ? title!.trim() : null,
      pinned: pinned,
    );
    if (entry.pending case final pending?) {
      await _save(entry, (summary: header, messages: pending.messages));
      return;
    }

    // Stage before the first await. A rapid pin after a rename (or a new
    // message) must include the new title even if that write is still pending.
    entry.summary = header;
    _publish();
    await entry.writes.run(() async {
      try {
        final revision = await _repository.update(
          header,
          expected: entry.committed!.revision,
        );
        entry.committed = (summary: header, revision: revision);
      } catch (_) {
        if (entry.summary == header) {
          entry.summary = entry.committed!.summary;
          _publish();
        }
        rethrow;
      }
    });
  }

  Future<void> delete(String id) async {
    final entry = _entries[id];
    if (entry == null) return;
    entry.ensureEditable();
    entry.deleting = true;
    try {
      await entry.writes.run(() async {
        await _repository.delete(id, expected: entry.committed?.revision);
        _entries.remove(id);
        _publish();
      });
    } finally {
      entry.deleting = false;
    }
  }

  @override
  void dismissWarning() {
    _warning = null;
    _publish();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
