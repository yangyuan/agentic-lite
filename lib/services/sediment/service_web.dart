import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import '../../model/model_transfer.dart';
import 'contract.dart';
import 'service.dart';

const _partialSuffix = SedimentResource.partialSuffix;

SedimentService createPlatformSedimentService() => _SedimentService();

class _SedimentService extends SedimentService {
  final Map<String, String> _objectUrls = {};

  @override
  Future<T> withLock<T>(
    SedimentResource resource,
    Future<T> Function() work, {
    bool wait = true,
  }) async {
    late T result;
    // Keep Dart errors on this side of the JS promise boundary. Rejecting the
    // callback promise would turn a typed write conflict into a JS error.
    Object? failure;
    StackTrace? trace;
    Future<void> runLocked(web.Lock? lock) async {
      try {
        if (lock == null) {
          throw StateError('Another window is changing this file.');
        }
        result = await work();
      } catch (error, stack) {
        failure = error;
        trace = stack;
      }
    }

    JSPromise<JSAny?> callback(web.Lock? lock) => runLocked(lock).toJS;
    await web.window.navigator.locks
        .request(
          'agentic-lite/${resource.id}',
          web.LockOptions(ifAvailable: !wait),
          callback.toJS,
        )
        .toDart;
    if (failure != null) Error.throwWithStackTrace(failure!, trace!);
    return result;
  }

  Future<web.Cache> _categoryCache(String category) {
    return web.window.caches.open(category).toDart;
  }

  @override
  Future<List<SedimentResource>> listResources({
    required String category,
    String? suffix,
    bool includePartial = false,
  }) async {
    final cache = await _categoryCache(category);
    final requests = (await cache.keys().toDart).toDart;
    final resources = <SedimentResource>[];

    for (final request in requests) {
      final name = Uri.tryParse(request.url)?.pathSegments.lastOrNull;
      if (name == null) continue;
      if (!includePartial && name.endsWith(_partialSuffix)) continue;
      if (suffix != null && !name.endsWith(suffix)) continue;

      resources.add(SedimentResource(category: category, name: name));
    }

    resources.sort((left, right) => left.name.compareTo(right.name));
    return resources;
  }

  @override
  Future<bool> hasExpectedSize(SedimentResource resource, int bytes) async {
    final cache = await _categoryCache(resource.category);
    final response = await cache.match(resource.name.toJS).toDart;
    if (response == null) return false;
    final length = int.tryParse(response.headers.get('content-length') ?? '');
    // Older cache entries did not include Content-Length. Blob.size doesn't
    // require allocating a multi-gigabyte ArrayBuffer on the Dart heap.
    return (length ?? (await response.blob().toDart).size) == bytes;
  }

  @override
  Future<String?> pathFor(SedimentResource resource) async {
    final objectUrl = _objectUrls[resource.id];
    if (objectUrl != null) return objectUrl;

    final cache = await _categoryCache(resource.category);
    final cachedResponse = await cache.match(resource.name.toJS).toDart;
    if (cachedResponse == null) return null;
    return _objectUrlFromBlob(resource, await cachedResponse.blob().toDart);
  }

  @override
  Future<String?> readText(SedimentResource resource) async {
    final cache = await _categoryCache(resource.category);
    final response = await cache.match(resource.name.toJS).toDart;
    if (response == null) return null;
    return (await response.text().toDart).toDart;
  }

  @override
  Future<Uint8List> readBytes(SedimentResource resource) async {
    final cache = await _categoryCache(resource.category);
    final response = await cache.match(resource.name.toJS).toDart;
    if (response == null) throw StateError('Attachment no longer exists.');
    return (await response.arrayBuffer().toDart).toDart.asUint8List();
  }

  @override
  Future<void> writeBytes(SedimentResource resource, Uint8List bytes) async {
    final cache = await _categoryCache(resource.category);
    await cache.put(resource.name.toJS, web.Response(bytes.toJS)).toDart;
  }

  @override
  Future<void> writeText(SedimentResource resource, String text) async {
    final cache = await _categoryCache(resource.category);
    await cache.put(resource.name.toJS, web.Response(text.toJS)).toDart;
  }

  @override
  Future<void> transportFromInternet(UriTransportTask request) async {
    final uri = request.uri;
    final cache = await _categoryCache(request.resource.category);
    final cacheKey = request.resource.name;
    final partialKey = '$cacheKey$_partialSuffix';
    final partialResponse = await cache.match(partialKey.toJS).toDart;
    var partialBlob = partialResponse == null
        ? null
        : await partialResponse.blob().toDart;
    if (partialBlob != null && cacheKey.endsWith('.litertlm')) {
      final header = await partialBlob
          .slice(0, TransportTask.signature.length)
          .text()
          .toDart;
      if (header.toDart != TransportTask.signature) {
        partialBlob = null;
        await cache.delete(partialKey.toJS).toDart;
      }
    }
    var receivedBytes = partialBlob?.size.toInt() ?? 0;
    if (receivedBytes > 0 && receivedBytes == request.expected?.bytes) {
      // Reverify locally after Stop during verification. A range request at
      // EOF would discard the complete download on a 416 response.
      return _writeCacheResource(
        request: request,
        resource: request.resource,
        stream: const Stream.empty(),
        initialBytes: receivedBytes,
        initialBlob: partialBlob,
        cachePartial: true,
      );
    }
    final abort = web.AbortController();
    request.abort = () => abort.abort();

    try {
      request.checkCancelled();
      final headers = web.Headers();
      if (receivedBytes > 0) headers.set('range', 'bytes=$receivedBytes-');
      var response = await web.window
          .fetch(
            uri.toString().toJS,
            web.RequestInit(headers: headers, signal: abort.signal),
          )
          .toDart
          .timeout(TransportTask.idleTimeout);
      if (receivedBytes > 0 &&
          (response.status == 200 || response.status == 416)) {
        await cache.delete(partialKey.toJS).toDart;
        partialBlob = null;
        receivedBytes = 0;
        if (response.status == 416) {
          response = await web.window
              .fetch(uri.toString().toJS, web.RequestInit(signal: abort.signal))
              .toDart
              .timeout(TransportTask.idleTimeout);
        }
      }

      if (response.status < 200 || response.status >= 300) {
        throw StateError('Download failed with HTTP ${response.status}');
      }
      if (response.headers.get('content-type')?.contains('text/html') == true) {
        throw const FormatException('Received a web page instead of a model.');
      }

      int? estimatedSize;
      if (response.status == 206) {
        estimatedSize = contentLengthFromRange(
          response.headers.get('content-range'),
          receivedBytes,
        );
        if (estimatedSize == null) {
          final contentLength = int.tryParse(
            response.headers.get('content-length') ?? '',
          );
          estimatedSize = contentLength != null
              ? receivedBytes + contentLength
              : null;
        }
      } else {
        estimatedSize = int.tryParse(
          response.headers.get('content-length') ?? '',
        );
      }
      await _writeCacheResource(
        request: request,
        resource: request.resource,
        stream: _responseByteStream(response),
        estimatedSize: estimatedSize,
        initialBytes: receivedBytes,
        initialBlob: partialBlob,
        cachePartial: true,
      );
    } finally {
      abort.abort();
      request.abort = null;
    }
  }

  @override
  Future<void> transportFromStream(StreamTransportTask request) async {
    await _writeCacheResource(
      request: request,
      resource: request.resource,
      stream: request.stream,
      estimatedSize: request.estimatedSize,
    );
  }

  Future<void> _writeCacheResource({
    required TransportTask request,
    required SedimentResource resource,
    required Stream<List<int>> stream,
    int? estimatedSize,
    int initialBytes = 0,
    web.Blob? initialBlob,
    bool cachePartial = false,
  }) async {
    final cache = await _categoryCache(resource.category);
    final cacheKey = resource.name;
    final partialKey = '$cacheKey$_partialSuffix';
    final parts = <JSAny>[];
    final buffer = <JSAny>[];
    var buffered = 0;
    if (initialBlob != null) parts.add(initialBlob);
    var receivedBytes = initialBytes;

    request.checkCancelled();
    final total = request.checkedLength(estimatedSize);
    request.report(initialBytes, total);

    // Release JS byte arrays in batches. A cache.put per network chunk copies
    // the entire prefix repeatedly for multi-gigabyte model files.
    void flush() {
      if (buffer.isEmpty) return;
      parts.add(web.Blob(buffer.toJS));
      buffer.clear();
      buffered = 0;
    }

    try {
      await for (final chunk in request.validate(
        stream,
        offset: initialBytes,
      )) {
        request.checkCancelled();
        final bytes = chunk is Uint8List ? chunk : Uint8List.fromList(chunk);
        buffer.add(bytes.toJS);
        buffered += bytes.length;
        receivedBytes += bytes.length;
        if (buffered >= 8 * 1024 * 1024) flush();
        request.report(receivedBytes, total);
      }

      request.checkCancelled();
      if (receivedBytes == 0 || (total != null && receivedBytes != total)) {
        throw const FormatException('The model transfer was incomplete.');
      }
      flush();
      final blob = web.Blob(parts.toJS);
      await request.verify(
        () => _responseByteStream(web.Response(blob)),
        receivedBytes,
      );
      final headers = web.Headers()..set('content-length', '$receivedBytes');
      await cache
          .put(
            cacheKey.toJS,
            web.Response(blob, web.ResponseInit(headers: headers)),
          )
          .toDart;
      releasePath(resource);
      try {
        await cache.delete(partialKey.toJS).toDart;
      } catch (_) {
        // A failed cleanup cannot undo cache.put. Model deletion also clears
        // its partial entry.
      }
    } catch (error) {
      if (cachePartial &&
          error is FormatException &&
          total != null &&
          receivedBytes >= total) {
        await cache.delete(partialKey.toJS).toDart;
      } else if (cachePartial &&
          receivedBytes > initialBytes &&
          (total == null || receivedBytes <= total) &&
          request.phase != TransferPhase.saving) {
        flush();
        await cache
            .put(partialKey.toJS, web.Response(web.Blob(parts.toJS)))
            .toDart;
      }
      rethrow;
    }
  }

  @override
  Future<void> delete(SedimentResource resource) async {
    final cache = await _categoryCache(resource.category);
    final cacheKey = resource.name;
    await cache.delete(cacheKey.toJS).toDart;
    await cache.delete('$cacheKey$_partialSuffix'.toJS).toDart;
    releasePath(resource);
  }

  @override
  void dispose() {
    for (final objectUrl in _objectUrls.values) {
      web.URL.revokeObjectURL(objectUrl);
    }
    _objectUrls.clear();
    super.dispose();
  }

  Stream<List<int>> _responseByteStream(web.Response response) async* {
    final body = response.body;
    if (body == null) {
      throw StateError('Download response does not provide a readable stream.');
    }

    final reader = body.getReader() as web.ReadableStreamDefaultReader;
    try {
      while (true) {
        final readResult = await reader.read().toDart.timeout(
          TransportTask.idleTimeout,
        );
        if (readResult.done) break;

        final value = readResult.value;
        if (value == null) continue;

        yield (value as JSUint8Array).toDart;
      }
    } finally {
      reader.releaseLock();
    }
  }

  String _objectUrlFromBlob(SedimentResource resource, web.Blob blob) {
    releasePath(resource);
    final objectUrl = web.URL.createObjectURL(blob);
    _objectUrls[resource.id] = objectUrl;
    return objectUrl;
  }

  @override
  void releasePath(SedimentResource resource) {
    final objectUrl = _objectUrls.remove(resource.id);
    if (objectUrl != null) {
      web.URL.revokeObjectURL(objectUrl);
    }
  }
}
