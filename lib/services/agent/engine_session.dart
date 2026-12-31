import 'dart:async';

import 'package:litertlm/litertlm.dart' show Message;

import '../../agent/agent.dart';
import '../../agent/config.dart';

/// These are inactivity limits. A long reply that keeps producing tokens has
/// no overall deadline.
class EngineTimeouts {
  const EngineTimeouts({
    this.preparation = const Duration(minutes: 3),
    this.silence = const Duration(minutes: 2),
    this.stop = const Duration(seconds: 5),
    this.close = const Duration(seconds: 10),
  });

  final Duration preparation;
  final Duration silence;
  final Duration stop;
  final Duration close;
}

class EngineUnresponsive implements Exception {
  const EngineUnresponsive(this.operation);
  final String operation;

  @override
  String toString() =>
      'The model stopped responding while $operation. Retry to restart it.';
}

/// Owns one engine and at most one generation. The application serializes
/// prepare and unload. Stop can run while a generation is in flight.
final class EngineSession {
  EngineSession(this._create, this._timeouts);

  final Agent Function(AgentConfig) _create;
  final EngineTimeouts _timeouts;
  Agent? _agent;
  ModelConfig? _model;
  _Turn? _turn;

  bool get loaded => _model != null;

  Future<void> prepare(AgentConfig? config) async {
    if (_turn != null) throw StateError('The model is generating.');
    if (_model != config?.model) await unload();
    if (config == null) return;

    final current = _agent;
    final agent = _agent = current ?? _create(config);
    final preparing = Future.sync(
      () => current == null ? agent.initialize() : agent.reset(config),
    );
    try {
      await preparing.timeout(_timeouts.preparation);
      _model = config.model;
    } on TimeoutException {
      _detach();
      // A Future timeout does not stop foreign code. Retire this handle and
      // wait for initialization to settle before touching its resources.
      unawaited(_retireAfter(preparing, agent));
      throw const EngineUnresponsive('preparing the conversation');
    } catch (_) {
      await unload();
      rethrow;
    }
  }

  Future<void> generate(Message prompt, void Function(Message) onChunk) async {
    if (_turn != null || !loaded) throw StateError('The model is not ready.');
    final agent = _agent!;
    final turn = _turn = _Turn(agent, _timeouts);
    try {
      await turn.run(prompt, onChunk);
    } on EngineUnresponsive {
      // Late events can only reach this retired subscription. Never hand an
      // unresponsive conversation back to a subsequent prompt.
      _detach();
      agent.dispose().ignore();
      rethrow;
    } finally {
      _turn = null;
    }
  }

  Future<void> stop() async => _turn?.stop();

  void _detach() {
    _agent = null;
    _model = null;
  }

  static Future<void> _retireAfter(Future<void> pending, Agent agent) async {
    try {
      await pending;
    } catch (_) {
      // The timeout has already been reported to the caller.
    }
    agent.dispose().ignore();
  }

  Future<void> unload() async {
    final agent = _agent;
    if (agent == null) return;
    _turn?.abandon();
    _detach();
    try {
      await agent.dispose().timeout(_timeouts.close);
    } on TimeoutException {
      throw const EngineUnresponsive('closing the model');
    }
  }
}

/// Cancellation has its own deadline, independent of the next token. A stream
/// that never closes after cancel must not leave the workspace in Stopping.
final class _Turn {
  _Turn(this.agent, this.timeouts);

  final Agent agent;
  final EngineTimeouts timeouts;
  final _done = Completer<void>();
  Timer? _watchdog;
  bool _stopping = false;

  void _watch(Duration limit, String operation) {
    _watchdog?.cancel();
    _watchdog = Timer(limit, () => _fail(EngineUnresponsive(operation)));
  }

  void _fail(Object error, [StackTrace? trace]) {
    if (!_done.isCompleted) _done.completeError(error, trace);
  }

  void abandon() {
    _watchdog?.cancel();
    if (!_done.isCompleted) _done.complete();
  }

  Future<void> run(Message prompt, void Function(Message) onChunk) async {
    StreamSubscription<Message>? subscription;
    _watch(timeouts.silence, 'waiting for a response');
    try {
      subscription = agent
          .sendMessage(prompt)
          .listen(
            (message) {
              if (_done.isCompleted || _stopping) return;
              _watch(timeouts.silence, 'waiting for a response');
              try {
                onChunk(message);
              } catch (error, trace) {
                _fail(error, trace);
              }
            },
            onError: _fail,
            onDone: () {
              if (!_done.isCompleted) _done.complete();
            },
          );
      await _done.future;
    } finally {
      _watchdog?.cancel();
      // A broken stream may itself never finish cancellation. Disposing the
      // owning agent is responsible for releasing native resources.
      subscription?.cancel().ignore();
    }
  }

  Future<void> stop() async {
    if (_done.isCompleted || _stopping) return;
    _stopping = true;
    _watch(timeouts.stop, 'stopping the response');
    try {
      await agent.cancel().timeout(timeouts.stop);
    } catch (_) {
      _fail(const EngineUnresponsive('stopping the response'));
    }
  }
}
