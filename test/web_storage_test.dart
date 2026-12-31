@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:typed_data';

import 'package:agentic/services/history.dart';
import 'package:agentic/services/sediment.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litertlm/litertlm.dart';
import 'package:web/web.dart' as web;

import 'transfer_cases.dart';

void main() {
  test('a complete browser download can finish verification offline', () async {
    final storage = createSedimentService();
    final resource = SedimentResource(
      category: 'models-test',
      name: '${ChatHistory.newId()}.litertlm',
    );
    addTearDown(() async {
      await storage.delete(resource);
      storage.dispose();
    });
    await checkOfflineVerification(storage, resource);
  });

  test(
    'web model verification preserves the previous install on failure',
    () async {
      final storage = createSedimentService();
      final resource = SedimentResource(
        category: 'models-test',
        name: '${ChatHistory.newId()}.litertlm',
      );
      addTearDown(() async {
        await storage.delete(resource);
        storage.dispose();
      });
      await checkModelInstallation(storage, resource);
    },
  );

  test(
    'the browser lock protects competing writers and binary media',
    () async {
      final firstStore = createSedimentService();
      final secondStore = createSedimentService();
      final id = ChatHistory.newId();
      final category = 'browser-history-$id';
      final first = ChatHistory(firstStore, category: category);
      final second = ChatHistory(secondStore, category: category);
      addTearDown(() async {
        first.dispose();
        second.dispose();
        firstStore.dispose();
        secondStore.dispose();
        await web.window.caches.delete(category).toDart;
      });
      final bytes = Uint8List.fromList([5, 1, 2]);
      await first.save(id, [
        Message.userContents(Contents([Content.imageBytes(bytes)])),
      ]);
      final a = await first.open(id);
      final b = await second.open(id);
      await Future.wait([
        first.save(id, [...a, Message.modelText('first')]),
        second.save(id, [...b, Message.modelText('second')]),
      ]);
      expect([
        first.status(id),
        second.status(id),
      ], unorderedEquals([SaveState.saved, SaveState.conflict]));
      final stale = first.isUnsaved(id) ? first : second;
      final copy = await stale.saveCopy(id);
      final original = await stale.open(id);
      final fork = await stale.open(copy);
      expect(original.last.text, isNot(fork.last.text));
      expect(
        (fork.first.contents.values.single as ImageBytesContent).bytes,
        bytes,
      );
      await stale.delete(copy);
      await stale.delete(id);
      expect(await firstStore.listResources(category: category), isEmpty);
    },
  );

  test(
    'Cache Storage saves, updates and removes a conversation across reloads',
    () async {
      final storage = createSedimentService();
      final id = ChatHistory.newId();
      final first = ChatHistory(storage, category: 'preview-chats');
      final restored = ChatHistory(storage, category: 'preview-chats');
      addTearDown(() async {
        await restored.delete(id);
        restored.dispose();
        first.dispose();
        storage.dispose();
      });
      await first.save(id, [
        Message.user('How are you?'),
        Message.modelText('Fine'),
      ]);
      await first.update(id, title: 'My conversation', pinned: true);
      await restored.load();
      expect(restored.byId(id)?.title, 'My conversation');
      expect(restored.byId(id)?.pinned, isTrue);
      expect((await restored.messages(id)).last.text, 'Fine');
      await restored.delete(id);
      expect(await storage.listResources(category: 'preview-chats'), isEmpty);
    },
  );

  test(
    'import batches binary chunks without truncating or duplicating bytes',
    () async {
      final storage = createSedimentService();
      final resource = SedimentResource(
        category: 'models-test',
        name: '${ChatHistory.newId()}.litertlm',
      );
      addTearDown(() async {
        await storage.delete(resource);
        storage.dispose();
      });
      const chunkLength = 1024 * 1024;
      final input = Stream<List<int>>.fromIterable([
        'LITE'.codeUnits,
        'RTLM'.codeUnits,
        for (var i = 0; i < 10; i++)
          Uint8List(chunkLength)..fillRange(0, chunkLength, i + 1),
      ]);
      final task = StreamTransportTask(
        resource: resource,
        stream: input,
        estimatedSize: 8 + 10 * chunkLength,
      );
      await storage.transportFromStream(task);
      expect(task.progress, 1);
      final path = (await storage.pathFor(resource))!;
      expect(path.startsWith('blob:'), isTrue);
      final response = await web.window.fetch(path.toJS).toDart;
      final stored = (await response.arrayBuffer().toDart).toDart.asUint8List();
      expect(stored.length, task.estimatedSize);
      expect(String.fromCharCodes(stored.take(8)), 'LITERTLM');
      for (var i = 0; i < 10; i++) {
        expect(stored[8 + chunkLength * i], i + 1);
        expect(stored[7 + chunkLength * (i + 1)], i + 1);
      }
      task.dispose();
      await storage.delete(resource);
      expect(await storage.pathFor(resource), isNull);
    },
  );

  test(
    'web downloads resume a valid prefix and restart a corrupt one',
    () async {
      final storage = createSedimentService();
      final resource = SedimentResource(
        category: 'models-test',
        name: '${ChatHistory.newId()}.litertlm',
      );
      final cache = await web.window.caches.open(resource.category).toDart;
      const contents = 'LITERTLM123456789';
      final url = web.URL.createObjectURL(web.Blob([contents.toJS].toJS));
      addTearDown(() async {
        web.URL.revokeObjectURL(url);
        await storage.delete(resource);
        storage.dispose();
      });
      for (final prefix in ['LITERTLM12', '<html>']) {
        await cache
            .put(resource.partialName.toJS, web.Response(prefix.toJS))
            .toDart;
        expect(
          await storage.listResources(category: resource.category),
          isEmpty,
        );
        final task = UriTransportTask(
          resource: resource,
          uri: Uri.parse(url),
          expected: fileFor(resource.name, contents),
        );
        await storage.transportFromInternet(task);
        expect(await storage.readText(resource), contents);
        expect(
          (await storage.listResources(
            category: resource.category,
            includePartial: true,
          )).single.name,
          resource.name,
        );
        task.dispose();
        await storage.delete(resource);
      }
    },
  );
}
