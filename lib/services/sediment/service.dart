import 'package:flutter/foundation.dart';

import 'contract.dart';

/// Storage needed by the chat repository. Implementations hold an exclusive
/// lock across the version check and commit, including across browser tabs.
abstract interface class DocumentStore {
  Future<List<SedimentResource>> listResources({
    required String category,
    String? suffix,
    bool includePartial = false,
  });

  Future<T> withLock<T>(
    SedimentResource resource,
    Future<T> Function() work, {
    bool wait = true,
  });

  Future<String?> readText(SedimentResource resource);

  Future<void> writeText(SedimentResource resource, String text);

  Future<Uint8List> readBytes(SedimentResource resource);

  Future<void> writeBytes(SedimentResource resource, Uint8List bytes);

  Future<void> delete(SedimentResource resource);
}

abstract class SedimentService implements DocumentStore {
  void dispose() {}

  /// Checks existing installs without mapping their contents into memory.
  Future<bool> hasExpectedSize(SedimentResource resource, int bytes);

  Future<String?> pathFor(SedimentResource resource);

  /// Release the browser's object URL without evicting the stored file.
  void releasePath(SedimentResource resource) {}

  Future<void> transportFromInternet(UriTransportTask request);

  Future<void> transportFromStream(StreamTransportTask request);

  @protected
  int? contentLengthFromRange(String? contentRange, int offset) {
    // Cross-origin browser downloads may hide this header. If it is present,
    // reject overlapping or missing bytes before appending to a partial file.
    if (contentRange == null) return null;
    final range = RegExp(
      r'^bytes (\d+)-(\d+)/(\d+|\*)$',
      caseSensitive: false,
    ).firstMatch(contentRange.trim());
    if (range == null ||
        int.tryParse(range[1]!) != offset ||
        int.parse(range[2]!) < offset) {
      throw const FormatException(
        'The server returned the wrong byte range. Remove the partial download and try again.',
      );
    }
    return int.tryParse(range[3]!);
  }
}
