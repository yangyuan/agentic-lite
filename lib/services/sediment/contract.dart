import 'dart:async';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../../model/model_file.dart';
import '../../model/model_transfer.dart';

class SedimentResource {
  const SedimentResource({required this.category, required this.name});

  final String category;
  final String name;

  String get id => '$category/$name';
  static const partialSuffix = '.download';
  String get partialName => '$name$partialSuffix';
}

sealed class TransportTask extends ChangeNotifier implements ModelTransfer {
  TransportTask({required this.resource, this.expected});

  final SedimentResource resource;
  final ModelFile? expected;
  static const signature = 'LITERTLM';
  static const idleTimeout = Duration(seconds: 45);

  final _notifications = Stopwatch();
  TransferPhase _phase = TransferPhase.transferring;
  double? _progress;
  bool _cancelled = false;
  VoidCallback? abort;

  @override
  TransferPhase get phase => _phase;
  @override
  double? get progress => _progress;
  bool get cancelled => _cancelled;

  @override
  void cancel() {
    if (_phase == TransferPhase.saving || _cancelled) return;
    _cancelled = true;
    abort?.call();
  }

  void checkCancelled() {
    if (_cancelled) throw StateError('Transfer stopped.');
  }

  // Check the container signature even if the server returned a 200 status.
  // Keep the prefix out of the partial file until it has been validated.
  Stream<List<int>> validate(
    Stream<List<int>> input, {
    required int offset,
  }) async* {
    if (offset > 0 || !resource.name.endsWith('.litertlm')) {
      yield* input;
      return;
    }
    var matched = 0;
    await for (final chunk in input) {
      checkCancelled();
      if (matched < signature.length) {
        var i = 0;
        while (matched < signature.length && i < chunk.length) {
          if (chunk[i++] != signature.codeUnitAt(matched++)) {
            throw const FormatException('This file is not a LiteRT-LM model.');
          }
        }
        if (matched < signature.length) continue;
        yield signature.codeUnits;
        if (i < chunk.length) yield chunk.sublist(i);
      } else {
        yield chunk;
      }
    }
    if (matched != signature.length) {
      throw const FormatException('Incomplete LiteRT-LM model header.');
    }
  }

  int? checkedLength(int? declaredLength) {
    final expectedLength = expected?.bytes;
    if (expectedLength != null &&
        declaredLength != null &&
        expectedLength != declaredLength) {
      throw FormatException(
        'This file has the wrong size. Choose ${expected!.name} ($expectedLength bytes).',
      );
    }
    return expectedLength ?? declaredLength;
  }

  void report(int count, int? total) {
    if (total != null && count > total) {
      throw const FormatException('The file exceeds the expected size.');
    }
    _progress = total == null || total == 0 ? null : count / total;
    if (!_notifications.isRunning ||
        _notifications.elapsedMilliseconds >= 80 ||
        count == total) {
      _notifications
        ..reset()
        ..start();
      notifyListeners();
    }
  }

  /// Check the *assembled* file, including any bytes from a previous download.
  /// A partial response alone cannot establish the identity of its prefix.
  Future<void> verify(Stream<List<int>> Function() read, int length) async {
    checkCancelled();
    if (expected case final file?) {
      checkedLength(length);
      _phase = TransferPhase.verifying;
      _progress = 0;
      notifyListeners();
      final digest = await sha256.bind(_slices(read(), length)).single;
      checkCancelled();
      if (digest.toString() != file.sha256) {
        throw const FormatException(
          'The file does not match this model. Download it again or choose the original file.',
        );
      }
    }
    _phase = TransferPhase.saving;
    _progress = 1;
    notifyListeners();
  }

  // A Blob stream can produce large chunks, and a succession of microtasks
  // alone never yields to rendering or cancellation on the browser's UI thread.
  Stream<List<int>> _slices(Stream<List<int>> source, int length) async* {
    const chunkSize = 32 * 1024;
    final frame = Stopwatch()..start();
    var processed = 0;
    await for (final chunk in source) {
      final bytes = chunk is Uint8List ? chunk : Uint8List.fromList(chunk);
      for (var offset = 0; offset < bytes.length; offset += chunkSize) {
        checkCancelled();
        final end = math.min(offset + chunkSize, bytes.length);
        yield Uint8List.sublistView(bytes, offset, end);
        processed += end - offset;
        report(processed, length);
        if (frame.elapsedMilliseconds >= 4) {
          await Future<void>.delayed(Duration.zero);
          frame.reset();
        }
      }
    }
    if (processed != length) {
      throw const FormatException('The model transfer was incomplete.');
    }
  }
}

class UriTransportTask extends TransportTask {
  UriTransportTask({
    required super.resource,
    required this.uri,
    super.expected,
  });

  final Uri uri;
}

class StreamTransportTask extends TransportTask {
  StreamTransportTask({
    required super.resource,
    super.expected,
    required this._stream,
    required this.estimatedSize,
  });

  final Stream<List<int>> _stream;
  final int estimatedSize;

  // An OS file provider can stop responding mid-read. Cancel the active
  // subscription directly so Stop doesn't depend on the next byte arriving.
  Stream<List<int>> get stream async* {
    checkCancelled();
    final input = StreamIterator(_stream);
    abort = () => input.cancel().ignore();
    try {
      while (await input.moveNext().timeout(TransportTask.idleTimeout)) {
        checkCancelled();
        yield input.current;
      }
      checkCancelled();
    } finally {
      abort = null;
      input.cancel().ignore();
    }
  }
}
