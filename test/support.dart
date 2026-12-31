import 'dart:async';
import 'dart:typed_data';

import 'package:agentic/services/sediment.dart';
import 'package:agentic/services/serial_executor.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void resetPreferences() {
  SharedPreferencesAsyncPlatform.instance =
      InMemorySharedPreferencesAsync.empty();
}

class MemoryStorage extends SedimentService {
  final _writes = SerialExecutor();

  @override
  Future<T> withLock<T>(
    SedimentResource resource,
    Future<T> Function() work, {
    bool wait = true,
  }) => _writes.run(work);
  final documents = <String, String>{};
  final attachments = <String, Uint8List>{};
  final paths = <String, String>{};
  final opened = <String>[];
  final released = <String>[];
  bool failWrites = false;
  Completer<void>? deleteGate;
  bool failDeletes = false;

  @override
  Future<List<SedimentResource>> listResources({
    required String category,
    String? suffix,
    bool includePartial = false,
  }) async => [
    for (final key
        in documents.keys.followedBy(paths.keys).followedBy(attachments.keys))
      if (key.startsWith('$category/') &&
          key.endsWith(suffix ?? '') &&
          (includePartial || !key.endsWith(SedimentResource.partialSuffix)))
        SedimentResource(category: category, name: key.split('/').last),
  ];

  @override
  Future<bool> hasExpectedSize(SedimentResource resource, int bytes) async =>
      paths.containsKey(resource.id);

  @override
  Future<String?> pathFor(SedimentResource resource) async {
    opened.add(resource.id);
    return paths[resource.id];
  }

  @override
  void releasePath(SedimentResource resource) => released.add(resource.id);

  @override
  Future<String?> readText(SedimentResource resource) async =>
      documents[resource.id];

  @override
  Future<Uint8List> readBytes(SedimentResource resource) async =>
      attachments[resource.id]!;

  @override
  Future<void> writeBytes(SedimentResource resource, Uint8List bytes) async {
    if (failWrites) throw StateError('Out of space');
    attachments[resource.id] = bytes;
  }

  @override
  Future<void> writeText(SedimentResource resource, String text) async {
    if (failWrites) throw StateError('Out of space');
    documents[resource.id] = text;
  }

  @override
  Future<void> transportFromInternet(UriTransportTask request) async =>
      paths[request.resource.id] = request.resource.name;

  @override
  Future<void> transportFromStream(StreamTransportTask request) async {
    await request.stream.drain<void>();
    paths[request.resource.id] = request.resource.name;
  }

  @override
  Future<void> delete(SedimentResource resource) async {
    if (deleteGate case final gate?) await gate.future;
    if (failDeletes) throw StateError('Storage unavailable');
    attachments.remove(resource.id);
    documents.remove(resource.id);
    paths.remove(resource.id);
    paths.remove('${resource.category}/${resource.partialName}');
  }
}
