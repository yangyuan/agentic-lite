import 'dart:async';
import 'dart:convert';

import 'package:agentic/model/model_file.dart';
import 'package:agentic/model/model_transfer.dart';
import 'package:agentic/services/sediment.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

ModelFile fileFor(String name, String content) => ModelFile(
  repository: 'test',
  revision: 'fixed',
  name: name,
  bytes: content.length,
  sha256: sha256.convert(utf8.encode(content)).toString(),
);

Future<void> checkOfflineVerification(
  SedimentService storage,
  SedimentResource resource,
) async {
  const content = 'LITERTLM-received';
  final expected = fileFor(resource.name, content);
  final partial = SedimentResource(
    category: resource.category,
    name: resource.partialName,
  );
  UriTransportTask resume() => UriTransportTask(
    resource: resource,
    expected: expected,
    // This URI deliberately has no HTTP handler. No network access is needed.
    uri: Uri.parse('offline:already-downloaded'),
  );
  await storage.writeText(partial, 'LITERTLM-damaged!');
  final invalid = resume();
  await expectLater(
    storage.transportFromInternet(invalid),
    throwsFormatException,
  );
  expect(await storage.readText(partial), isNull);
  expect(await storage.pathFor(resource), isNull);
  invalid.dispose();

  await storage.writeText(partial, content);
  final stopped = resume();
  stopped.addListener(() {
    if (stopped.phase == TransferPhase.verifying) stopped.cancel();
  });
  await expectLater(storage.transportFromInternet(stopped), throwsStateError);
  expect(await storage.readText(partial), content);
  expect(await storage.pathFor(resource), isNull);
  stopped.dispose();

  final valid = resume();
  await storage.transportFromInternet(valid);
  expect(await storage.readText(resource), content);
  expect(await storage.readText(partial), isNull);
  valid.dispose();
}

Future<void> checkModelInstallation(
  SedimentService storage,
  SedimentResource resource,
) async {
  const content = 'LITERTLM-original';
  final expected = fileFor(resource.name, content);
  StreamTransportTask upload(String data) => StreamTransportTask(
    resource: resource,
    expected: expected,
    stream: Stream.value(utf8.encode(data)),
    estimatedSize: data.length,
  );

  final valid = upload(content);
  final phases = <TransferPhase>{};
  valid.addListener(() => phases.add(valid.phase));
  await storage.transportFromStream(valid);
  expect(phases, containsAllInOrder(TransferPhase.values));
  expect(await storage.hasExpectedSize(resource, expected.bytes), isTrue);
  expect(await storage.hasExpectedSize(resource, 8), isFalse);
  valid.dispose();

  for (final wrong in ['LITERTLM', 'LITERTLM-damaged!']) {
    final task = upload(wrong);
    await expectLater(storage.transportFromStream(task), throwsFormatException);
    expect(await storage.readText(resource), content);
    task.dispose();
  }
  final stopped = upload(content);
  stopped.addListener(() {
    if (stopped.phase == TransferPhase.verifying) stopped.cancel();
  });
  await expectLater(storage.transportFromStream(stopped), throwsStateError);
  expect(await storage.readText(resource), content);
  stopped.dispose();

  final stalled = StreamController<List<int>>();
  final waiting = Completer<void>();
  stalled.onListen = waiting.complete;
  final unfinished = StreamTransportTask(
    resource: resource,
    expected: expected,
    stream: stalled.stream,
    estimatedSize: content.length,
  );
  final importing = storage.transportFromStream(unfinished);
  await waiting.future;
  unfinished.cancel();
  await expectLater(
    importing.timeout(const Duration(seconds: 2)),
    throwsStateError,
  );
  expect(stalled.hasListener, isFalse);
  expect(await storage.readText(resource), content);
  await stalled.close();
  unfinished.dispose();
}
