import 'dart:convert';
import 'dart:typed_data';

import 'package:agentic/services/history.dart';
import 'package:agentic/services/history/chat_repository.dart';
import 'package:agentic/services/sediment.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litertlm/litertlm.dart';

import 'support.dart';

void main() {
  test(
    'failed media cleanup does not invalidate a committed revision',
    () async {
      final storage = MemoryStorage();
      final history = ChatHistory(storage);
      final id = ChatHistory.newId();
      final photo = Content.imageBytes(Uint8List.fromList([1, 2, 3]));
      await history.save(id, [
        Message.userContents(Contents([photo])),
      ]);
      expect(storage.attachments, hasLength(1));
      storage.failDeletes = true;
      await history.save(id, [Message.user('Without attachment')]);
      expect(history.status(id), SaveState.saved);
      await history.save(id, [Message.user('Next revision')]);
      expect(history.status(id), SaveState.saved);
      expect((await history.open(id)).single.text, 'Next revision');
    },
  );

  test('failed metadata writes roll back to the committed summary', () async {
    final storage = MemoryStorage();
    final history = ChatHistory(storage);
    final id = ChatHistory.newId();
    await history.save(id, [Message.user('First title')]);
    storage.failWrites = true;
    await expectLater(
      Future.wait([
        history.update(id, title: 'Lost title'),
        history.update(id, pinned: true),
      ]),
      throwsStateError,
    );
    expect(history.byId(id)!.title, 'First title');
    expect(history.byId(id)!.pinned, isFalse);
    storage.failWrites = false;
    await history.update(id, pinned: true);
    expect(history.byId(id)!.title, 'First title');
    expect(history.byId(id)!.pinned, isTrue);
  });

  test(
    'rapid rename, pin and reply compose without overwriting metadata',
    () async {
      final storage = MemoryStorage();
      final history = ChatHistory(storage);
      final id = ChatHistory.newId();
      final prompt = Message.user('Initial');
      await history.save(id, [prompt]);
      await Future.wait([
        history.update(id, title: 'Edited'),
        history.update(id, pinned: true),
      ]);
      expect(history.byId(id)!.title, 'Edited');
      expect(history.byId(id)!.pinned, isTrue);
      await Future.wait([
        history.update(id, title: 'Final name'),
        history.save(id, [prompt, Message.modelText('Answer')]),
      ]);
      final reopened = ChatHistory(storage);
      await reopened.load();
      expect(reopened.byId(id)!.title, 'Final name');
      expect(reopened.byId(id)!.pinned, isTrue);
      expect((await reopened.open(id)).last.text, 'Answer');
    },
  );

  test(
    'two open editors cannot replace each other, even on a simultaneous save',
    () async {
      final storage = MemoryStorage();
      final a = ChatHistory(storage);
      final b = ChatHistory(storage);
      final id = ChatHistory.newId();
      final first = [Message.user('Question'), Message.modelText('Initial')];
      await a.save(id, first);
      await b.load();
      await b.open(id);
      await Future.wait([
        a.save(id, [...first, Message.user('A')]),
        b.save(id, [...first, Message.user('B')]),
      ]);
      expect(a.status(id), SaveState.saved);
      expect(b.status(id), SaveState.conflict);
      expect((await b.messages(id)).last.text, 'B');
      expect((await a.messages(id)).last.text, 'A');
      final copy = await b.saveCopy(id);
      expect(copy, isNot(id));
      expect(b.chats, hasLength(2));
      expect((await b.open(id)).last.text, 'A');
      expect((await b.open(copy)).last.text, 'B');
      expect(b.isUnsaved(copy), isFalse);
    },
  );

  test('a deleted chat cannot be silently revived by a stale window', () async {
    final db = MemoryStorage();
    final a = ChatHistory(db);
    final b = ChatHistory(db);
    final id = ChatHistory.newId();
    await a.save(id, [Message.user('original')]);
    await b.load();
    await a.delete(id);
    await b.save(id, [Message.user('stale')]);
    expect(db.documents, isEmpty);
    expect(b.status(id), SaveState.conflict);
    await expectLater(b.delete(id), throwsA(isA<ChatConflict>()));
    final saved = await b.saveCopy(id);
    expect(b.byId(id), isNull);
    expect(saved, isNot(id));
    expect(db.documents.length, 1);
  });

  test('optimistic locking also protects rename, pin and delete', () async {
    final storage = MemoryStorage();
    final a = ChatHistory(storage);
    final b = ChatHistory(storage);
    final id = ChatHistory.newId();
    await a.save(id, [Message.user('original')]);
    await b.load();
    await a.update(id, title: 'New title');
    await expectLater(b.update(id, pinned: true), throwsA(isA<ChatConflict>()));
    await expectLater(b.delete(id), throwsA(isA<ChatConflict>()));
    await b.open(id);
    await b.update(id, pinned: true);
    expect(b.byId(id)!.title, 'New title');
    expect(b.byId(id)!.pinned, isTrue);
  });

  test(
    'legacy inline media migrates once and is not read while indexing',
    () async {
      final storage = _CountingStorage();
      final id = ChatHistory.newId();
      final bytes = Uint8List.fromList([1, 2, 3, 4]);
      final legacy = Message.userContents(
        Contents([
          Content.imageBytes(bytes),
          Content.audioBytes(bytes),
          Content.text('Note'),
        ]),
      );
      storage.documents['chats/$id.json'] = jsonEncode({
        'title': 'Before migration',
        'updated': '2026-12-30T14:00:00Z',
        'pinned': true,
        'messages': [legacy.toJson()],
      });
      final history = ChatHistory(storage);
      await history.load();
      final messages = await history.open(id);
      await history.save(id, [...messages, Message.modelText('ok')]);
      expect(storage.documents.values.single, isNot(contains('"blob"')));
      expect(storage.attachments, hasLength(2));
      final next = ChatHistory(storage);
      await next.load();
      await next.update(id, pinned: false);
      expect(storage.readCount, 0);
      final opened = await next.open(id);
      expect(storage.readCount, 2);
      expect(
        (opened.first.contents.values.first as ImageBytesContent).bytes,
        bytes,
      );
      await next.save(id, [...opened, Message.user('One more question')]);
      expect(storage.writeCount, 2);
      expect(next.chats.single.title, 'Before migration');
      await next.delete(id);
      expect(storage.documents, isEmpty);
      expect(storage.attachments, isEmpty);
    },
  );
}

class _CountingStorage extends MemoryStorage {
  int readCount = 0;
  int writeCount = 0;

  @override
  Future<Uint8List> readBytes(SedimentResource resource) {
    readCount++;
    return super.readBytes(resource);
  }

  @override
  Future<void> writeBytes(SedimentResource resource, Uint8List bytes) {
    writeCount++;
    return super.writeBytes(resource, bytes);
  }
}
