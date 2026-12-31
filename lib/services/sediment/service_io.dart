import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import '../serial_executor.dart';
import 'contract.dart';
import 'service.dart';

const _partialSuffix = SedimentResource.partialSuffix;

SedimentService createPlatformSedimentService({Directory? root}) =>
    _SedimentService(root);

class _SedimentService extends SedimentService {
  _SedimentService(this._root);
  final Directory? _root;
  // POSIX file locks are process-wide. Also serialize local writers before
  // acquiring the OS lock shared with other instances of the native app.
  static final _locks = <String, SerialExecutor>{};

  @override
  Future<T> withLock<T>(
    SedimentResource resource,
    Future<T> Function() work, {
    bool wait = true,
  }) async {
    final directory = await _categoryDirectory(resource.category);
    // Model installations can last minutes. Give each its own lock, separate
    // from the short document transactions that share a category lock.
    final name = resource.name.endsWith('.litertlm')
        ? '.${resource.name}.write.lock'
        : '.write.lock';
    final path = '${directory.path}/$name';
    final queue = _locks.putIfAbsent(path, SerialExecutor.new);
    if (!wait && queue.busy) {
      throw StateError('Another operation is changing this file.');
    }
    try {
      return await queue.run(() async {
        final lock = await File(path).open(mode: FileMode.append);
        try {
          await lock.lock(
            wait ? FileLock.blockingExclusive : FileLock.exclusive,
          );
          return await work();
        } finally {
          // Closing the descriptor releases the OS lock, also on failure.
          await lock.close();
        }
      });
    } finally {
      if (!queue.busy) _locks.remove(path);
    }
  }

  Future<Directory> _categoryDirectory(String category) async {
    final supportDirectory = _root ?? await getApplicationSupportDirectory();
    final directory = Directory(
      '${supportDirectory.path}${Platform.pathSeparator}$category',
    );
    await directory.create(recursive: true);
    return directory;
  }

  Future<String> _resourcePath(SedimentResource resource) async {
    final directory = await _categoryDirectory(resource.category);
    return '${directory.path}${Platform.pathSeparator}${resource.name}';
  }

  @override
  Future<List<SedimentResource>> listResources({
    required String category,
    String? suffix,
    bool includePartial = false,
  }) async {
    final directory = await _categoryDirectory(category);
    final resources = <SedimentResource>[];

    await for (final entity in directory.list(
      recursive: false,
      followLinks: false,
    )) {
      if (entity is! File) continue;

      final name = entity.uri.pathSegments.last;
      if (name.startsWith('.') && name.endsWith('.write.lock')) continue;
      if (!includePartial && name.endsWith(_partialSuffix)) continue;
      if (suffix != null && !name.endsWith(suffix)) continue;

      resources.add(SedimentResource(category: category, name: name));
    }

    resources.sort((left, right) => left.name.compareTo(right.name));
    return resources;
  }

  @override
  Future<bool> hasExpectedSize(SedimentResource resource, int bytes) async {
    final stat = await FileStat.stat(await _resourcePath(resource));
    return stat.type == FileSystemEntityType.file && stat.size == bytes;
  }

  @override
  Future<String?> pathFor(SedimentResource resource) async {
    final path = await _resourcePath(resource);
    return await File(path).exists() ? path : null;
  }

  @override
  Future<String?> readText(SedimentResource resource) async {
    final file = File(await _resourcePath(resource));
    if (!await file.exists()) return null;
    return file.readAsString();
  }

  @override
  Future<Uint8List> readBytes(SedimentResource resource) async =>
      File(await _resourcePath(resource)).readAsBytes();

  @override
  Future<void> writeBytes(SedimentResource resource, Uint8List bytes) async {
    final path = await _resourcePath(resource);
    final pending = File('$path$_partialSuffix');
    try {
      await pending.writeAsBytes(bytes, flush: true);
      await pending.rename(path);
    } finally {
      if (await pending.exists()) await pending.delete();
    }
  }

  @override
  Future<void> writeText(SedimentResource resource, String text) async {
    final path = await _resourcePath(resource);
    final pending = File('$path$_partialSuffix');
    await pending.writeAsString(text, flush: true);
    await pending.rename(path);
  }

  @override
  Future<void> transportFromInternet(UriTransportTask request) async {
    final uri = request.uri;
    final destinationPath = await _resourcePath(request.resource);
    final partialFile = File('$destinationPath$_partialSuffix');
    var partialBytes = await partialFile.exists()
        ? await partialFile.length()
        : 0;
    if (partialBytes > 0 && partialBytes == request.expected?.bytes) {
      // Stop during verification leaves a complete but untrusted download.
      // Run the normal verify-and-commit path without another range request.
      return _writeLocalFile(
        request: request,
        resource: request.resource,
        stream: const Stream.empty(),
        initialBytes: partialBytes,
        append: true,
      );
    }
    final client = HttpClient()..connectionTimeout = TransportTask.idleTimeout;
    request.abort = () => client.close(force: true);

    try {
      request.checkCancelled();
      if (partialBytes > 0 && request.resource.name.endsWith('.litertlm')) {
        final prefix = await partialFile
            .openRead(0, TransportTask.signature.length)
            .fold<List<int>>(<int>[], (bytes, chunk) => bytes..addAll(chunk));
        if (String.fromCharCodes(prefix) != TransportTask.signature) {
          partialBytes = 0;
          await partialFile.delete();
        }
      }
      final httpRequest = await client.getUrl(uri);
      if (partialBytes > 0) {
        httpRequest.headers.add(
          HttpHeaders.rangeHeader,
          'bytes=$partialBytes-',
        );
      }
      var response = await httpRequest.close().timeout(
        TransportTask.idleTimeout,
      );
      if (partialBytes > 0 &&
          response.statusCode == HttpStatus.requestedRangeNotSatisfiable) {
        await response.timeout(TransportTask.idleTimeout).drain<void>();
        partialBytes = 0;
        response = await (await client.getUrl(uri))
            .close()
            .timeout(TransportTask.idleTimeout);
      }
      if (response.headers.contentType?.mimeType == 'text/html') {
        throw const FormatException('Received a web page instead of a model.');
      }

      var appendToPartialFile = false;
      var receivedBytes = 0;
      int? estimatedSize;

      if (response.statusCode == HttpStatus.partialContent) {
        appendToPartialFile = partialBytes > 0;
        receivedBytes = partialBytes;
        estimatedSize = contentLengthFromRange(
          response.headers.value('content-range'),
          partialBytes,
        );
        if (estimatedSize == null && response.contentLength > 0) {
          estimatedSize = partialBytes + response.contentLength;
        }
      } else if (response.statusCode == HttpStatus.ok) {
        estimatedSize = response.contentLength > 0
            ? response.contentLength
            : null;
      } else if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException(
          'Download failed with HTTP ${response.statusCode}',
          uri: uri,
        );
      } else {
        estimatedSize = response.contentLength > 0
            ? response.contentLength
            : null;
      }

      await _writeLocalFile(
        request: request,
        resource: request.resource,
        stream: response.timeout(TransportTask.idleTimeout),
        estimatedSize: estimatedSize,
        initialBytes: receivedBytes,
        append: appendToPartialFile,
      );
    } finally {
      request.abort = null;
      client.close(force: true);
    }
  }

  @override
  Future<void> transportFromStream(StreamTransportTask request) async {
    await _writeLocalFile(
      request: request,
      resource: request.resource,
      stream: request.stream,
      estimatedSize: request.estimatedSize,
    );
  }

  Future<void> _writeLocalFile({
    required TransportTask request,
    required SedimentResource resource,
    required Stream<List<int>> stream,
    int? estimatedSize,
    int initialBytes = 0,
    bool append = false,
  }) async {
    final destinationPath = await _resourcePath(resource);
    final partialFile = File(
      request is StreamTransportTask
          ? '$destinationPath.import$_partialSuffix'
          : '$destinationPath$_partialSuffix',
    );
    var receivedBytes = initialBytes;

    request.checkCancelled();
    final total = request.checkedLength(estimatedSize);
    request.report(initialBytes, total);
    try {
      if (!append && await partialFile.exists()) {
        await partialFile.delete();
      }

      final sink = await partialFile.open(
        mode: append ? FileMode.append : FileMode.write,
      );
      try {
        await for (final chunk in request.validate(
          stream,
          offset: initialBytes,
        )) {
          request.checkCancelled();
          receivedBytes += chunk.length;
          request.report(receivedBytes, total);
          await sink.writeFrom(chunk);
        }
        await sink.flush();
      } finally {
        await sink.close();
      }

      request.checkCancelled();
      if (receivedBytes == 0 || (total != null && receivedBytes != total)) {
        throw const FormatException('The model transfer was incomplete.');
      }
      await request.verify(partialFile.openRead, receivedBytes);
      // Keep the current installation intact until its replacement is valid.
      await partialFile.rename(destinationPath);
      if (request is StreamTransportTask) {
        final download = File('$destinationPath$_partialSuffix');
        try {
          if (await download.exists()) await download.delete();
        } on FileSystemException {
          // The import is committed. Deleting the model also removes this file.
        }
      }
    } catch (error) {
      if ((request is StreamTransportTask ||
              (error is FormatException &&
                  total != null &&
                  receivedBytes >= total)) &&
          await partialFile.exists()) {
        await partialFile.delete();
      }
      rethrow;
    }
  }

  @override
  Future<void> delete(SedimentResource resource) async {
    final destinationFile = File(await _resourcePath(resource));
    final partialFile = File('${destinationFile.path}$_partialSuffix');
    if (await destinationFile.exists()) {
      await destinationFile.delete();
    }
    if (await partialFile.exists()) {
      await partialFile.delete();
    }
    if (resource.category == 'models' && resource.name.endsWith('.litertlm')) {
      final pendingImport = File(
        '${destinationFile.path}.import$_partialSuffix',
      );
      if (await pendingImport.exists()) await pendingImport.delete();
      // The CPU runtime puts large per-executor caches next to the model.
      final cacheName = RegExp(
        '^${RegExp.escape(resource.name)}'
        r'_\d+_\d+(?:\.\w+)?\.xnnpack_cache$',
      );
      await for (final entry in destinationFile.parent.list(
        followLinks: false,
      )) {
        if (entry is File && cacheName.hasMatch(entry.uri.pathSegments.last)) {
          await entry.delete();
        }
      }
    }
  }
}
