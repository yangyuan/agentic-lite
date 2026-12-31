import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:litertlm/litertlm.dart' hide ModelInfo;

import '../agent/agent.dart';
import '../agent/config.dart';
import '../agent/event.dart';
import '../application/chat_session.dart';
import '../model/attachments.dart';
import '../model/catalog.dart' show ModelInfo;
import '../model/chat_message.dart';
import 'agent/engine_session.dart';
import 'agent/isolate.dart'
    if (dart.library.io) 'agent/isolate_io.dart'
    as platform;
import 'agent/live_reply.dart';
import 'chat_messages.dart';
import 'history.dart';
import 'model.dart';
import 'preferences.dart';

export '../application/chat_session.dart' show AgentState, Submission;
export '../model/chat_message.dart' show MessageStatus;

class AgentService extends ChangeNotifier implements ChatSession {
  AgentService({
    required this.models,
    required this.preferences,
    required this.history,
    Agent Function(AgentConfig)? createAgent,
    Future<void>? initialization,
    EngineTimeouts timeouts = const EngineTimeouts(),
  }) : _engine = EngineSession(createAgent ?? platform.createAgent, timeouts) {
    models.addListener(_settingsChanged);
    preferences.addListener(_settingsChanged);
    if (initialization == null) {
      _settingsChanged();
    } else {
      _state = AgentState.restoring;
      _startup = _restore(initialization);
    }
  }

  @override
  final ModelService models;
  @override
  final Preferences preferences;
  @override
  final ChatHistory history;
  final EngineSession _engine;
  final _messages = <Message>[];
  String? _chatId;
  bool _temporary = false;
  bool _disposed = false;
  (ModelConfig?, String, int?)? _requested;
  Future<void> _pending = Future.value();
  Future<void>? _startup;
  final _partial = LiveReply();
  final _views = Expando<ChatMessage>();
  List<ChatMessage>? _transcript;
  AgentState _state = AgentState.init;
  String? _error;

  @override
  List<ChatMessage> get messages => _transcript ??= List.unmodifiable(
    _messages.map((message) => _views[message] ??= visibleMessage(message)),
  );

  /// Token updates only rebuild the current reply, not the entire workspace.
  @override
  ValueListenable<ChatMessage?> get streaming => _partial;
  @override
  AgentState get state => _state;
  @override
  String? get error => _error;
  @override
  String? get chatId => _chatId;
  @override
  bool get temporary => _temporary;
  @override
  bool get generating =>
      _state == AgentState.inferencing || _state == AgentState.stopping;
  @override
  bool get busy => _state != AgentState.init && _state != AgentState.standby;

  Future<void> get ready async {
    await _startup;
    await _pending;
  }

  Future<void> _restore(Future<void> initialization) async {
    try {
      await initialization;
    } on TimeoutException {
      _error = 'Restoring saved settings or models took too long. You can still open chats and choose a model.';
    } catch (error) {
      _error = 'Could not restore the previous setup. $error';
    }
    if (_disposed) return;
    _state = AgentState.init;
    _settingsChanged();
    _notify();
  }

  void _notify() {
    _transcript = null;
    if (!_disposed) notifyListeners();
  }

  @override
  bool get canReload => _state == AgentState.init && models.config != null;

  @override
  Future<void> retryInitialization() async {
    if (canReload) await reload();
  }

  @override
  Future<void> useModel(ModelPreference choice) async {
    if (busy) throw StateError('Wait for the current operation to finish.');
    final previous = models.config;
    await models.savePreference(choice);
    if (models.config == previous && canReload) unawaited(reload());
  }

  @override
  Future<void> unloadModel() async {
    if (busy) throw StateError('Wait for the current operation to finish.');
    await models.unload();
    await ready;
  }

  @override
  Future<void> removeModel(ModelInfo model) async {
    if (models.preference?.model == model) await unloadModel();
    await models.deleteModel(model);
  }

  @override
  void dismissError() {
    _error = null;
    _notify();
  }

  @override
  void toggleTemporary() {
    if (_messages.isNotEmpty || generating) return;
    _temporary = !_temporary;
    _notify();
  }

  void _settingsChanged() {
    if (_state == AgentState.restoring ||
        _state == AgentState.changingChat ||
        _disposed) {
      return;
    }
    final next = (
      models.config,
      preferences.instruction,
      preferences.maxTokens,
    );
    if (_requested == next || generating) return;
    _requested = next;
    if (_engine.loaded || models.config != null || busy) {
      unawaited(reload());
    }
  }

  /// All engine creation, conversation resets, and disposal run in order.
  /// A cancelled handle must never receive a second prompt.
  Future<void> reload({List<Message>? context, bool clearError = true}) {
    if (generating || _disposed) return _pending;
    if (clearError) _error = null;
    _state = AgentState.preparing;
    _notify();
    final requested = _requested;
    return _pending = _pending.then((_) async {
      if (_disposed || requested != _requested) return;
      try {
        final model = models.config;
        await _engine.prepare(
          model == null
              ? null
              : AgentConfig(
                  model: model,
                  systemInstruction: preferences.instruction,
                  maxOutputTokens: preferences.maxTokens,
                  initialMessages: _contextFor(context ?? _messages),
                ),
        );
      } catch (error) {
        _error = 'Could not prepare the model. $error';
      } finally {
        if (!_disposed && requested == _requested) {
          _state = _engine.loaded ? AgentState.standby : AgentState.init;
          _notify();
        }
      }
    });
  }

  // Interrupted turns with no response have no corresponding model context.
  // Keep them visible in the UI, but avoid consecutive user turns on replay.
  List<Message> _contextFor(List<Message> input) {
    final context = <Message>[];
    for (final message in input) {
      if (message.role == Role.model &&
          message.text.isEmpty &&
          message.toolCalls.isEmpty) {
        continue;
      }
      if (message.role == Role.user && context.lastOrNull?.role == Role.user) {
        context.removeLast();
      }
      context.add(message);
    }
    if (context.lastOrNull?.role == Role.user) context.removeLast();
    return context;
  }

  @override
  Future<bool> openChat(String? id, {VoidCallback? onOpened}) async {
    if (busy || (id != null && id == _chatId)) return false;
    _state = AgentState.changingChat;
    _notify();
    try {
      final messages = id == null ? <Message>[] : await history.open(id);
      if (_disposed) return false;
      _messages
        ..clear()
        ..addAll(messages);
      _chatId = id;
      _temporary = false;
      _partial.clear();
      // The view can switch drafts even when the new model context takes
      // several seconds to prefill.
      onOpened?.call();
      await reload();
      _settingsChanged();
      return true;
    } catch (error) {
      _state = _engine.loaded ? AgentState.standby : AgentState.init;
      _error = 'Could not open this chat. $error';
      _notify();
      _settingsChanged();
      return false;
    }
  }

  @override
  Future<void> deleteChat(String id, {VoidCallback? onClosed}) async {
    if (busy) throw StateError('Wait for the current operation to finish.');
    if (id != _chatId) return history.delete(id);
    final before = _state;
    _state = AgentState.changingChat;
    _notify();
    try {
      await history.delete(id);
      if (_disposed) return;
      _messages.clear();
      _chatId = null;
      onClosed?.call();
      await reload();
    } finally {
      if (_state == AgentState.changingChat) _state = before;
      _notify();
      _settingsChanged();
    }
  }

  @override
  Future<void> retry() async {
    if (_state != AgentState.standby) return;
    final index = _messages.lastIndexWhere((m) => m.role == Role.user);
    if (index < 0) return;
    final prompt = _messages[index];
    final previous = _messages.sublist(index + 1);
    await reload(context: _messages.sublist(0, index));
    if (_disposed || _state != AgentState.standby) return;
    _messages.removeRange(index, _messages.length);
    await _generate(prompt, replacing: previous);
  }

  @override
  Future<void> recoverSave() async {
    final id = _chatId;
    if (id == null || busy || _disposed) return;
    if (history.status(id) == SaveState.failed) {
      await history.retrySave(id);
      return;
    }
    if (history.status(id) != SaveState.conflict) return;
    final before = _state;
    _state = AgentState.changingChat;
    _notify();
    try {
      _chatId = await history.saveCopy(id);
    } catch (error) {
      _error = 'Could not save a copy. $error';
    } finally {
      _state = before;
      _notify();
      _settingsChanged();
    }
  }

  @override
  Future<void> stop() async {
    if (_state != AgentState.inferencing) return;
    _state = AgentState.stopping;
    _notify();
    await _engine.stop();
  }

  @override
  Submission submit({
    required String text,
    required List<PhotoAttachment> photos,
    AudioAttachment? audio,
  }) {
    if (busy || _disposed) return Submission.busy;
    final prompt = text.trim();
    if (prompt.isEmpty && photos.isEmpty && audio == null) {
      return Submission.empty;
    }
    if (_state != AgentState.standby) return Submission.chooseModel;
    if (photos.isNotEmpty && models.preference?.visionBackend == null) {
      return Submission.unsupportedImage;
    }
    if (audio != null && models.preference?.audioBackend == null) {
      return Submission.unsupportedAudio;
    }
    unawaited(send(makePrompt(prompt, photos, audio)));
    return Submission.accepted;
  }

  Future<void> send(Message message) => _generate(message);

  Future<void> _generate(Message message, {List<Message>? replacing}) async {
    if (_state != AgentState.standby || message.contents.isEmpty || _disposed) {
      return;
    }
    _state = AgentState.inferencing;
    _error = null;
    if (!_temporary) _chatId ??= ChatHistory.newId();
    final promptIndex = _messages.length;
    _messages.add(message);
    _notify();

    // A tab can close or the OS can evict a mobile app during generation.
    // The previous answer is the checkpoint for a retry. Keep it persisted
    // until a complete replacement is available.
    final id = _chatId;
    final checkpoint = id == null || replacing != null
        ? null
        : history.save(id, [
            ..._messages,
            Message.model(finishReason: 'error'),
          ]);
    final buffer = ResponseBuffer();
    var complete = false;
    try {
      await _engine.generate(message, (chunk) {
        if (_disposed) return;
        final previousCount = _messages.length;
        _messages.addAll(buffer.add(chunk));
        _partial.update(buffer);
        complete = chunk.isEndOfTurn;
        if (chunk.finishReason == 'max_tokens') {
          _error = 'This chat has reached the context limit. Start a new chat to continue.';
        }
        if (_messages.length != previousCount) _notify();
      });
    } on EngineUnresponsive catch (error) {
      _error = error.toString();
    } catch (error) {
      if (_state != AgentState.stopping) {
        _error = 'No complete response. $error';
      }
    } finally {
      if (!_disposed) {
        final stopped = _state == AgentState.stopping;
        final keepPrevious =
            replacing != null &&
            (!complete ||
                stopped ||
                _messages.last.finishReason == 'error' ||
                _messages.last.finishReason == 'cancelled' ||
                (_messages.last.text.isEmpty &&
                    _messages.last.toolCalls.isEmpty));
        if (keepPrevious) {
          _messages.removeRange(promptIndex + 1, _messages.length);
          _messages.addAll(replacing);
          _error ??= stopped ? 'Retry stopped. The previous answer was kept.' : 'The previous answer was kept because the retry produced no answer.';
        } else if (!complete) {
          _messages.add(
            Message.model(
              contents: buffer.partial?.contents ?? Contents.empty,
              finishReason: _state == AgentState.stopping
                  ? 'cancelled'
                  : 'error',
            ),
          );
        }
        _partial.clear();
        final saved = id == null || keepPrevious
            ? null
            : history.save(id, _messages);
        _state = _engine.loaded ? AgentState.standby : AgentState.init;
        if (_engine.loaded && (!complete || keepPrevious)) {
          await reload(clearError: false);
        } else {
          _notify();
        }
        _settingsChanged();
        // The UI is ready for the next prompt while writes drain in order.
        await checkpoint;
        await saved;
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    models.removeListener(_settingsChanged);
    preferences.removeListener(_settingsChanged);
    _partial.dispose();
    // Widget teardown has no remaining error surface. Wait for any in-flight
    // preparation before releasing its resources.
    _pending.then((_) => _engine.unload()).ignore();
    super.dispose();
  }
}
