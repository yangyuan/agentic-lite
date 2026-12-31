import 'dart:convert';
import 'dart:math';

import 'package:litertlm/litertlm.dart';

import '../../model/chat_summary.dart';
import '../sediment.dart';

typedef SavedChat = ({ChatSummary summary, String revision});
typedef ChatRecord = ({ChatSummary summary, List<Message> messages});

class ChatConflict implements Exception {
  const ChatConflict();

  @override
  String toString() => 'This chat changed in another window.';
}

/// The JSON manifest is the commit point. Media is immutable, lives beside the
/// manifest and is only read when opening a chat. Old inline blobs still load.
class ChatRepository {
  ChatRepository(this._store, this._category);

  final DocumentStore _store;
  final String _category;
  final _names = Expando<String>('persisted attachment');
  static final _random = Random.secure();

  static String newId() =>
      '${DateTime.now().microsecondsSinceEpoch}-${_random.nextInt(1 << 30)}';

  SedimentResource _manifest(String id) {
    if (!RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(id)) {
      throw const FormatException('Invalid chat identifier.');
    }
    return SedimentResource(category: _category, name: '$id.json');
  }

  SedimentResource _media(String id, String name) {
    if (!name.startsWith('$id.') ||
        !RegExp(r'^[a-zA-Z0-9_-]+\.[0-9-]+\.media$').hasMatch(name)) {
      throw const FormatException('Invalid chat attachment.');
    }
    return SedimentResource(category: _category, name: name);
  }

  Future<List<String>> ids() async {
    final files = await _store.listResources(
      category: _category,
      suffix: '.json',
    );
    return [for (final f in files) f.name.substring(0, f.name.length - 5)];
  }

  Future<_Manifest?> _read(String id) async {
    final text = await _store.readText(_manifest(id));
    return text == null
        ? null
        : _Manifest(id, jsonDecode(text) as Map<String, dynamic>);
  }

  Future<SavedChat?> summary(String id) async => (await _read(id))?.header;

  Future<({SavedChat header, List<Message> messages})> open(String id) =>
      _store.withLock(_manifest(id), () async {
        final file = await _read(id);
        if (file == null) throw StateError('This chat no longer exists.');
        final messages = <Message>[];
        for (final json in file.messages) {
          final parts = <Content>[];
          for (final part in _parts(json)) {
            if (part['media'] case final String name) {
              final bytes = await _store.readBytes(_media(id, name));
              _names[bytes] = name;
              parts.add(switch (part['type']) {
                'image' => Content.imageBytes(bytes),
                'audio' => Content.audioBytes(bytes),
                _ => throw const FormatException('Invalid attachment type.'),
              });
            } else {
              parts.add(Content.fromJson(part));
            }
          }
          final metadata = Message.fromJson({...json, 'content': null});
          messages.add(
            Message(
              role: metadata.role,
              contents: Contents(parts),
              toolCalls: metadata.toolCalls,
              channels: metadata.channels,
              finishReason: metadata.finishReason,
            ),
          );
        }
        return (header: file.header, messages: messages);
      });

  /// A version check and its write must share the same lock. Comparing only
  /// on open would let two tabs overwrite each other's completed answers.
  Future<_Manifest?> _check(String id, String? expected) async {
    final current = await _read(id);
    if (current?.revision != expected) throw const ChatConflict();
    return current;
  }

  Future<String> write(ChatRecord chat, {required String? expected}) {
    final header = chat.summary;
    final id = header.id;
    final target = _manifest(id);
    return _store.withLock(target, () async {
      final previous = await _check(id, expected);
      final existing = previous?.media ?? <String>{};
      final retained = <String>{};
      final created = <String>{};
      final revision = newId();
      try {
        final values = <Map<String, Object?>>[];
        for (final message in chat.messages) {
          final parts = <Map<String, Object?>>[];
          for (final part in message.contents.values) {
            final bytes = switch (part) {
              ImageBytesContent(:final bytes) ||
              AudioBytesContent(:final bytes) => bytes,
              _ => null,
            };
            if (bytes == null) {
              parts.add(part.toJson());
              continue;
            }
            var name = _names[bytes];
            if (name == null ||
                (!existing.contains(name) && !created.contains(name))) {
              name = '$id.${newId()}.media';
              await _store.writeBytes(_media(id, name), bytes);
              created.add(name);
              _names[bytes] = name;
            }
            retained.add(name);
            parts.add({
              'type': part is ImageBytesContent ? 'image' : 'audio',
              'media': name,
            });
          }
          values.add({
            'role': message.role.jsonName,
            'content': parts,
            'finish_reason': ?message.finishReason,
            if (message.toolCalls.isNotEmpty)
              'tool_calls': [
                for (final call in message.toolCalls) call.toJson(),
              ],
            if (message.channels.isNotEmpty) 'channels': message.channels,
          });
        }
        await _store.writeText(
          target,
          jsonEncode({
            'revision': revision,
            'title': header.title,
            'pinned': header.pinned,
            'updated': header.updated.toUtc().toIso8601String(),
            'messages': values,
          }),
        );
      } catch (_) {
        await _discardMedia(id, created);
        rethrow;
      }
      await _discardMedia(id, existing.difference(retained));
      return revision;
    });
  }

  Future<String> update(ChatSummary header, {required String expected}) {
    final target = _manifest(header.id);
    return _store.withLock(target, () async {
      final file = await _check(header.id, expected);
      final revision = newId();
      await _store.writeText(
        target,
        jsonEncode({
          ...file!.data,
          'title': header.title,
          'pinned': header.pinned,
          'revision': revision,
        }),
      );
      return revision;
    });
  }

  Future<void> delete(String id, {required String? expected}) {
    final target = _manifest(id);
    return _store.withLock(target, () async {
      final file = await _check(id, expected);
      if (file == null) return;
      await _store.delete(target);
      await _discardMedia(id, file.media);
    });
  }

  Future<void> _discardMedia(String id, Iterable<String> names) async {
    for (final name in names) {
      try {
        await _store.delete(_media(id, name));
      } catch (_) {
        // Storage errors, including rejected Cache Storage promises, cannot
        // roll back a committed document or replace the original write error.
      }
    }
  }
}

Iterable<Map<String, dynamic>> _parts(Map<String, dynamic> message) =>
    (message['content'] as List? ?? const []).cast<Map<String, dynamic>>();

class _Manifest {
  _Manifest(this.id, this.data);
  final String id;
  final Map<String, dynamic> data;

  // Before revisions were added, every save already carried an update time.
  String get revision => (data['revision'] ?? data['updated']) as String;
  Iterable<Map<String, dynamic>> get messages =>
      (data['messages'] as List).cast<Map<String, dynamic>>();
  Set<String> get media => {
    for (final message in messages)
      for (final part in _parts(message))
        if (part['media'] case final String name) name,
  };

  SavedChat get header => (
    revision: revision,
    summary: ChatSummary(
      id: id,
      title: data['title'] as String,
      updated: DateTime.parse(data['updated'] as String),
      pinned: data['pinned'] == true,
      searchText: [
        for (final message in messages)
          for (final part in _parts(message))
            if (part['type'] == 'text') part['text'] as String,
      ].join('\n'),
    ),
  );
}
