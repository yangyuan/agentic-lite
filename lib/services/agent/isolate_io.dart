import 'dart:async';
import 'dart:isolate';

import 'package:flutter/services.dart';
import 'package:litertlm/litertlm.dart';

import '../../agent/agent.dart';
import '../../agent/config.dart';

Agent createAgent(AgentConfig config) => _IsolatedAgent(config);

enum _Signal { reset, done, cancel, dispose }

/// The worker owns the engine for its whole lifetime. Only message deltas are
/// sent across the port, so streaming a long answer doesn't copy it per token.
class _IsolatedAgent implements Agent {
  _IsolatedAgent(this._initial);

  AgentConfig? _initial;
  final _events = ReceivePort();
  final _exited = Completer<void>();
  SendPort? _worker;
  Completer<void>? _operation;
  StreamController<Message>? _stream;

  @override
  Future<void> initialize() async {
    final ready = _operation = Completer<void>();
    _events.listen(_handleEvent);
    try {
      await Isolate.spawn(
        _run,
        (_events.sendPort, _initial!, RootIsolateToken.instance),
        onError: _events.sendPort,
        onExit: _events.sendPort,
        debugName: 'agentic-agent',
      );
    } catch (_) {
      _events.close();
      _exited.complete();
      rethrow;
    } finally {
      _initial = null;
    }
    await ready.future;
  }

  void _handleEvent(Object? event) {
    switch (event) {
      case SendPort():
        _worker = event;
        _completeOperation();
      case _Signal.reset:
        _completeOperation();
      case Message():
        _stream?.add(event);
      case _Signal.done:
        _closeStream();
      case RemoteError():
        _fail(event);
      case [final error, final trace]:
        _fail(RemoteError('$error', '$trace'));
      case null:
        _worker = null;
        _fail(StateError('The model worker stopped.'));
        _events.close();
        _exited.complete();
    }
  }

  void _completeOperation() {
    _operation?.complete();
    _operation = null;
  }

  void _fail(Object error) {
    _operation?.completeError(error);
    _operation = null;
    _stream?.addError(error);
    _closeStream();
  }

  void _closeStream() {
    final stream = _stream;
    _stream = null;
    if (stream != null) unawaited(stream.close());
  }

  SendPort get _idleWorker {
    if (_worker == null) throw StateError('The model worker is unavailable.');
    if (_operation != null || _stream != null) {
      throw StateError('The model worker is busy.');
    }
    return _worker!;
  }

  @override
  Future<void> reset(AgentConfig config) {
    final worker = _idleWorker;
    final ready = _operation = Completer<void>();
    worker.send(config);
    return ready.future;
  }

  @override
  Stream<Message> sendMessage(Message message) {
    final worker = _idleWorker;
    final stream = _stream = StreamController<Message>();
    stream.onListen = () => worker.send(message);
    stream.onCancel = () {
      if (identical(_stream, stream)) worker.send(_Signal.cancel);
    };
    return stream.stream;
  }

  @override
  Future<void> cancel() async {
    _worker?.send(_Signal.cancel);
  }

  @override
  Future<void> dispose() async {
    _worker?.send(_Signal.dispose);
    await _exited.future;
  }
}

Future<void> _run((SendPort, AgentConfig, RootIsolateToken?) start) async {
  final (events, config, token) = start;
  if (token != null) {
    BackgroundIsolateBinaryMessenger.ensureInitialized(token);
  }
  final requests = ReceivePort();
  final agent = Agent.create(config);

  Future<void> generate(Message prompt) async {
    try {
      await for (final chunk in agent.sendMessage(prompt)) {
        events.send(chunk);
      }
      events.send(_Signal.done);
    } catch (error, trace) {
      events.send(RemoteError('$error', '$trace'));
    }
  }

  try {
    await agent.initialize();
    events.send(requests.sendPort);
    await for (final request in requests) {
      switch (request) {
        case Message():
          // Keep receiving requests so Stop works during generation.
          unawaited(generate(request));
        case _Signal.cancel:
          await agent.cancel();
        case AgentConfig():
          await agent.reset(request);
          events.send(_Signal.reset);
        case _Signal.dispose:
          return;
      }
    }
  } catch (error, trace) {
    events.send(RemoteError('$error', '$trace'));
  } finally {
    requests.close();
    await agent.dispose();
    // Flutter's BackgroundIsolateBinaryMessenger owns a receive port for the
    // lifetime of this worker. Closing the command port alone won't exit it.
    Isolate.exit();
  }
}
