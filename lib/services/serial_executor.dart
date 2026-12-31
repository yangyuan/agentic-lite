import 'dart:async';

/// Run asynchronous mutations in order. Each caller receives its own error,
/// and a failure never prevents the next queued operation from starting.
class SerialExecutor {
  Future<void>? _tail;
  bool get busy => _tail != null;

  Future<T> run<T>(Future<T> Function() operation) async {
    final previous = _tail;
    final done = Completer<void>();
    _tail = done.future;
    if (previous != null) await previous;
    try {
      return await operation();
    } finally {
      if (identical(_tail, done.future)) _tail = null;
      done.complete();
    }
  }
}
