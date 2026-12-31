@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:agentic/model/catalog.dart';
import 'package:agentic/services/history.dart';
import 'package:agentic/services/model.dart';
import 'package:agentic/services/sediment/service_io.dart';
import 'package:agentic/services/sediment.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litertlm/litertlm.dart' show Message;
import 'package:shared_preferences/shared_preferences.dart';

import 'support.dart';
import 'transfer_cases.dart';

void main() {
  const resource = SedimentResource(
    category: 'models',
    name: 'example.litertlm',
  );
  late Directory root;
  late SedimentService storage;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('agentic_test_');
    storage = createPlatformSedimentService(root: root);
  });

  tearDown(() async {
    storage.dispose();
    await root.delete(recursive: true);
  });

  test(
    'a complete interrupted download is verified offline before installation',
    () => checkOfflineVerification(storage, resource),
  );

  test(
    'installation verifies size and digest before replacing an existing file',
    () => checkModelInstallation(storage, resource),
  );

  test(
    'a header alone cannot be imported or restored as a catalog model',
    () async {
      resetPreferences();
      final prefs = SharedPreferencesAsync();
      final models = ModelService(storage, prefs);
      addTearDown(models.dispose);
      final model = models.models.first;
      final selected = ModelPreference.defaults(model);
      await models.importFile(model, Stream.value(utf8.encode('LITERTLM')), 8);
      expect(models.isModelReady(model), isFalse);
      expect(models.error(model), contains('wrong size'));
      await storage.writeText(
        SedimentResource(category: 'models', name: model.fileName),
        'LITERTLM',
      );
      await prefs.setString('model', selected.toJson());
      await models.load();
      expect(models.isModelReady(model), isFalse);
      expect(models.preference, isNull);
      expect(models.config, isNull);
      await expectLater(models.savePreference(selected), throwsStateError);
      for (final entry in ModelCatalog.models) {
        final file = entry.file!;
        expect(file.url, contains('/resolve/${file.revision}/'));
        expect(file.revision, matches(RegExp(r'^[0-9a-f]{40}$')));
        expect(file.sha256, matches(RegExp(r'^[0-9a-f]{64}$')));
      }
    },
  );

  test(
    'an HTTP resume never combines a stale prefix with a new revision',
    () async {
      const body = 'LITERTLM-NEW-model';
      const stale = 'LITERTLM-OLD';
      final file = fileFor(resource.name, body);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        final response = request.response;
        if (request.headers.value('range') != null) {
          response.statusCode = 206;
          response.headers.set(
            'Content-Range',
            'bytes ${stale.length}-${body.length - 1}/${body.length}',
          );
          response.write(body.substring(stale.length));
        } else {
          response.write(body);
        }
        await response.close();
      });
      UriTransportTask download() => UriTransportTask(
        resource: resource,
        expected: file,
        uri: Uri.parse('http://127.0.0.1:${server.port}/file'),
      );
      await storage.writeText(
        SedimentResource(
          category: resource.category,
          name: resource.partialName,
        ),
        stale,
      );
      await expectLater(
        storage.transportFromInternet(download()),
        throwsFormatException,
      );
      expect(await storage.pathFor(resource), isNull);
      expect(
        await storage.listResources(category: 'models', includePartial: true),
        isEmpty,
      );
      await storage.transportFromInternet(download());
      expect(await storage.readText(resource), body);
    },
  );

  test('two native repositories serialize revisions on disk', () async {
    final other = createPlatformSedimentService(root: root);
    final first = ChatHistory(storage);
    final second = ChatHistory(other);
    final id = ChatHistory.newId();
    await first.save(id, [Message.user('Initial')]);
    await second.open(id);
    await Future.wait([
      first.save(id, [Message.user('First')]),
      second.save(id, [Message.user('Second')]),
    ]);
    expect([
      first.status(id),
      second.status(id),
    ], unorderedEquals([SaveState.saved, SaveState.conflict]));
    first.dispose();
    second.dispose();
    other.dispose();
  });

  StreamTransportTask upload(List<String> parts, {int? size}) =>
      StreamTransportTask(
        resource: resource,
        stream: Stream.fromIterable(parts.map(utf8.encode)),
        estimatedSize: size ?? parts.join().length,
      );

  test('native history atomically replaces a single record and ignores unfinished writes', () async {
    final history = ChatHistory(storage);
    final id = ChatHistory.newId();
    await history.save(id, [
      Message.user('Hello'),
      Message.modelText('Welcome'),
    ]);
    await history.update(id, title: '明天', pinned: true);
    await File('${root.path}/chats/broken.json.download')
        .writeAsString('partial');
    final restored = ChatHistory(storage);
    await restored.load();
    expect(restored.chats.single.title, '明天');
    expect(restored.chats.single.pinned, isTrue);
    expect((await restored.messages(id)).last.text, 'Welcome');
    await restored.delete(id);
    expect(await storage.listResources(category: 'chats'), isEmpty);
    history.dispose();
    restored.dispose();
  });

  test('split header, cancellation and invalid imports are handled without installing partial files', () async {
    for (final bad in [
      upload(['<html>oops']),
      upload(['LITE']),
      upload(['LITERTLM'], size: 24),
    ]) {
      await expectLater(
        storage.transportFromStream(bad),
        throwsFormatException,
      );
      expect(await storage.pathFor(resource), isNull);
      bad.dispose();
    }
    final cancelled = upload(['LITERTLM', 'cancelled'])..cancel();
    await expectLater(storage.transportFromStream(cancelled), throwsStateError);
    expect(await storage.pathFor(resource), isNull);
    cancelled.dispose();

    final valid = upload(['LIT', 'E', 'RTLM this is test data']);
    await storage.transportFromStream(valid);
    expect(valid.progress, 1);
    expect(
      await File((await storage.pathFor(resource))!).readAsString(),
      'LITERTLM this is test data',
    );
    valid.dispose();
  });

  test('deleting a model removes only its own runtime cache files', () async {
    await storage.transportFromStream(upload(['LITERTLM data']));
    final path = (await storage.pathFor(resource))!;
    final caches = [
      File('${path}_123_45.xnnpack_cache'),
      File('${path}_123_45.vision_encoder.xnnpack_cache'),
    ];
    final other = [
      File('${path}_example_45.xnnpack_cache'),
      File('${path}_123_45.other'),
      File('$path.other'),
    ];
    for (final file in [...caches, ...other]) {
      await file.writeAsString('test');
    }
    await storage.delete(resource);
    expect(await storage.pathFor(resource), isNull);
    expect(caches.any((f) => f.existsSync()), isFalse);
    expect(other.every((f) => f.existsSync()), isTrue);
  });

  test(
    'resumes an interrupted local HTTP transfer and rejects a web page',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final ranges = <String?>[];
      server.listen((request) async {
        final res = request.response;
        final range = request.headers.value('range');
        ranges.add(range);
        if (request.uri.path == '/bad') {
          res.headers.contentType = ContentType.html;
          res.write('<html>');
        } else if (range != null) {
          res.statusCode = 206;
          res.headers.set(
            'Content-Range',
            request.uri.path == '/wrong' ? 'bytes 7-10/12' : 'bytes 8-11/12',
          );
          res.write('1234');
        } else {
          res.write('LITERTLM1234');
        }
        await res.close();
      });
      UriTransportTask download(String route) => UriTransportTask(
        resource: resource,
        uri: Uri.parse('http://127.0.0.1:${server.port}/$route'),
      );
      await expectLater(
        storage.transportFromInternet(download('bad')),
        throwsFormatException,
      );
      final partial = File('${root.path}/models/${resource.name}.download');
      await partial.writeAsString('LITERTLM');
      expect(await storage.listResources(category: 'models'), isEmpty);
      expect(
        (await storage.listResources(
          category: 'models',
          includePartial: true,
        )).single.name,
        resource.partialName,
      );
      await expectLater(
        storage.transportFromInternet(download('wrong')),
        throwsFormatException,
      );
      expect(await partial.readAsString(), 'LITERTLM');
      expect(await storage.pathFor(resource), isNull);
      await storage.transportFromInternet(download('good'));
      expect(ranges.last, 'bytes=8-');
      expect(
        await File((await storage.pathFor(resource))!).readAsString(),
        'LITERTLM1234',
      );
      expect(await partial.exists(), isFalse);
      await storage.delete(resource);
      await partial.writeAsString('<html>bad download');
      await storage.transportFromInternet(download('good'));
      expect(ranges.last, isNull);
      expect(
        await File((await storage.pathFor(resource))!).readAsString(),
        'LITERTLM1234',
      );
      await storage.delete(resource);
      await partial.writeAsString('LITERTLM');
      await storage.delete(resource);
      expect(await partial.exists(), isFalse);
    },
  );
}
