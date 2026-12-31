import 'dart:async';

import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../application/chat_session.dart';
import '../../application/composer.dart';
import '../theme.dart';
import 'photo.dart';

class ChatBox extends StatefulWidget {
  const ChatBox({
    super.key,
    required this.agent,
    required this.compose,
    required this.controller,
    required this.focus,
    required this.onChooseModel,
    required this.compact,
  });

  final ChatSession agent;
  final Composer compose;
  final TextEditingController controller;
  final FocusNode focus;
  final VoidCallback onChooseModel;
  final bool compact;

  @override
  State<ChatBox> createState() => _ChatBoxState();
}

class _ChatBoxState extends State<ChatBox> {
  ChatSession get agent => widget.agent;
  Composer get compose => widget.compose;
  TextEditingController get controller => widget.controller;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onHide: _discardBackgroundAudio);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _discardBackgroundAudio() {
    if (compose.recording && !compose.processing) {
      unawaited(_audio(compose.cancelRecording));
    }
  }

  Future<void> _pickPhoto() async {
    try {
      await compose.pickPhoto();
    } catch (error) {
      if (mounted) notice(context, 'Could not open photo. $error');
    }
  }

  Future<void> _insertText() async {
    try {
      final file = await compose.pickText();
      if (!mounted || file == null) return;
      final draft = [
        if (controller.text.isNotEmpty) controller.text,
        file.name,
        file.text,
      ].join('\n\n');
      controller.value = TextEditingValue(
        text: draft,
        selection: TextSelection.collapsed(offset: draft.length),
      );
      widget.focus.requestFocus();
    } catch (error) {
      if (mounted) notice(context, 'Could not insert the file. $error');
    }
  }

  Future<void> _audio(Future<void> Function() operation) async {
    try {
      await compose.process(operation);
      if (!mounted) return;
      final state = WidgetsBinding.instance.lifecycleState;
      if (state == AppLifecycleState.hidden ||
          state == AppLifecycleState.paused) {
        _discardBackgroundAudio();
      }
    } catch (error) {
      if (mounted) notice(context, 'Microphone error. $error');
    }
  }

  void _submit([AudioAttachment? audio]) {
    if (agent.busy ||
        ((compose.processing || compose.recording) && audio == null)) {
      return;
    }
    final outcome = agent.submit(
      text: controller.text,
      photos: compose.photoAttachments,
      audio: audio,
    );
    switch (outcome) {
      case Submission.accepted:
        controller.clear();
        compose.replacePhotos(const []);
      case Submission.chooseModel:
        widget.onChooseModel();
      case Submission.unsupportedImage:
        notice(context, 'Select a model with vision or remove the photos.');
      case Submission.unsupportedAudio:
        notice(context, 'Select a model with voice support.');
      case Submission.empty || Submission.busy:
        return;
    }
  }

  void _sendAudio() {
    _audio(() async {
      final audio = await compose.stopRecording();
      if (!mounted) return;
      if (audio != null) {
        _submit(audio);
      } else {
        notice(context, 'No audio recorded.');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final model = agent.models.preference;
    final ready = agent.state == AgentState.standby;
    final compact = widget.compact;
    return ListenableBuilder(
      listenable: Listenable.merge([compose, widget.focus, controller]),
      builder: (context, _) {
        final recording = compose.recording;
        final working = compose.processing;
        final voice = model?.audioBackend != null;
        final photos = compose.photoAttachments;
        final hasInput = photos.isNotEmpty || controller.text.trim().isNotEmpty;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(compact ? 17 : 22),
            color: colors.surface,
            border: Border.all(
              color: widget.focus.hasFocus
                  ? colors.primary.withValues(alpha: 0.65)
                  : Color.lerp(colors.outlineVariant, colors.outline, 0.2)!,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.035),
                offset: const Offset(0, 3),
                blurRadius: 6,
              ),
              BoxShadow(
                color: colors.onSurface.withValues(alpha: 0.07),
                offset: const Offset(0, 10),
                blurRadius: 28,
              ),
            ],
          ),
          padding: EdgeInsets.fromLTRB(
            10,
            compact ? 8 : 15,
            10,
            compact ? 6 : 10,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (photos.isNotEmpty)
                SizedBox(
                  height: compact ? 46 : 78,
                  child: ListView.separated(
                    padding: const EdgeInsets.only(left: 8, bottom: 6),
                    scrollDirection: Axis.horizontal,
                    itemCount: photos.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (_, index) {
                      final photo = photos[index];
                      return _PhotoPreview(
                        photo: photo,
                        onRemove: () => compose.removePhotoAttachment(photo),
                      );
                    },
                  ),
                ),
              if (recording)
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 4, 8, 10),
                  child: Row(
                    children: [
                      Icon(
                        LucideIcons.audioLines,
                        size: 20,
                        color: colors.error,
                      ),
                      const SizedBox(width: 10),
                      const Flexible(child: _RecordingTime()),
                    ],
                  ),
                )
              else
                CallbackShortcuts(
                  bindings: {
                    if (controller.value.composing.isCollapsed)
                      for (final key in [
                        LogicalKeyboardKey.enter,
                        LogicalKeyboardKey.numpadEnter,
                      ]) ...{
                        if (agent.preferences.sendOnEnter)
                          SingleActivator(key, includeRepeats: false): _submit,
                        SingleActivator(
                          key,
                          control: true,
                          includeRepeats: false,
                        ): _submit,
                        SingleActivator(key, meta: true, includeRepeats: false):
                            _submit,
                      },
                  },
                  child: TextField(
                    controller: controller,
                    focusNode: widget.focus,
                    minLines: compact || agent.messages.isNotEmpty ? 1 : 2,
                    maxLines: compact ? 2 : 6,
                    textInputAction: TextInputAction.newline,
                    keyboardType: TextInputType.multiline,
                    style: theme.textTheme.bodyLarge,
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: 'Message Agentic Lite…',
                      hintStyle: theme.textTheme.bodyLarge?.copyWith(
                        color: colors.outline,
                      ),
                      contentPadding: EdgeInsets.fromLTRB(
                        10,
                        2,
                        10,
                        compact ? 4 : 12,
                      ),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                    ),
                  ),
                ),
              Row(
                children: [
                  if (recording) ...[
                    TextButton.icon(
                      onPressed: working
                          ? null
                          : () => _audio(compose.cancelRecording),
                      icon: const Icon(LucideIcons.x, size: 18),
                      label: const Text('Cancel'),
                    ),
                    const Spacer(),
                  ] else ...[
                    PopupMenuButton<String>(
                      enabled:
                          !working && agent.state != AgentState.changingChat,
                      tooltip: 'Add to message',
                      icon: const Icon(LucideIcons.paperclip, size: 20),
                      onSelected: (kind) => compose.process(
                        kind == 'photo' ? _pickPhoto : _insertText,
                      ),
                      itemBuilder: (_) => [
                        const PopupMenuItem(
                          value: 'text',
                          child: Row(
                            children: [
                              Icon(LucideIcons.fileText, size: 18),
                              SizedBox(width: 12),
                              Text('Insert text file'),
                            ],
                          ),
                        ),
                        if (model?.visionBackend != null)
                          const PopupMenuItem(
                            value: 'photo',
                            child: Row(
                              children: [
                                Icon(LucideIcons.image, size: 18),
                                SizedBox(width: 12),
                                Text('Attach photo'),
                              ],
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(width: 2),
                    Flexible(
                      child: _ModelButton(
                        agent: agent,
                        onPressed: widget.onChooseModel,
                      ),
                    ),
                  ],
                  const SizedBox(width: 4),
                  if (!recording && voice)
                    IconButton(
                      tooltip: 'Record voice message',
                      onPressed: ready && !working
                          ? () => _audio(compose.startRecording)
                          : null,
                      icon: const Icon(LucideIcons.mic, size: 20),
                    ),
                  const SizedBox(width: 4),
                  if (agent.generating)
                    IconButton.filled(
                      tooltip: 'Stop response',
                      onPressed: agent.state == AgentState.stopping
                          ? null
                          : agent.stop,
                      style: IconButton.styleFrom(
                        shape: const CircleBorder(),
                        backgroundColor: colors.primary,
                      ),
                      icon: Icon(
                        Icons.stop_rounded,
                        size: 22,
                        color: colors.onPrimary,
                      ),
                    )
                  else
                    IconButton.filled(
                      tooltip: recording ? 'Send recording' : 'Send message',
                      onPressed: agent.busy || working
                          ? null
                          : recording
                          ? _sendAudio
                          : hasInput
                          ? _submit
                          : null,
                      style: IconButton.styleFrom(
                        shape: const CircleBorder(),
                        fixedSize: const Size.square(40),
                        foregroundColor: colors.onPrimary,
                        backgroundColor: colors.primary,
                        disabledForegroundColor: colors.onPrimary,
                        disabledBackgroundColor: colors.primary.withValues(
                          alpha: 0.44,
                        ),
                      ),
                      icon: agent.state == AgentState.preparing || working
                          ? const SizedBox.square(
                              dimension: 17,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(LucideIcons.arrowUp, size: 21),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _RecordingTime extends StatefulWidget {
  const _RecordingTime();

  @override
  State<_RecordingTime> createState() => _RecordingTimeState();
}

class _RecordingTimeState extends State<_RecordingTime> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final minutes = _timer.tick ~/ 60;
    final seconds = (_timer.tick % 60).toString().padLeft(2, '0');
    return Text('Recording  $minutes:$seconds');
  }
}

class _ModelButton extends StatelessWidget {
  const _ModelButton({required this.agent, required this.onPressed});
  final ChatSession agent;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final preference = agent.models.preference;
    final selected = preference != null;
    final transfer = agent.models.activeTransfer;
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton(
        onPressed: agent.busy ? null : onPressed,
        style: TextButton.styleFrom(
          foregroundColor: selected ? colors.onSurfaceVariant : colors.primary,
          backgroundColor: selected ? null : colors.primaryContainer,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          minimumSize: const Size(0, 36),
          textStyle: Theme.of(context).textTheme.labelLarge
              ?.copyWith(fontSize: 13),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (transfer != null && !selected)
              ListenableBuilder(
                listenable: transfer,
                builder: (_, _) => SizedBox.square(
                  dimension: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    value: transfer.progress,
                  ),
                ),
              )
            else if (selected)
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color:
                      agent.state == AgentState.init ||
                          agent.state == AgentState.preparing
                      ? const Color(0xFFE8A742)
                      : const Color(0xFF28AB85),
                ),
              )
            else
              const Icon(LucideIcons.box, size: 16),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                agent.state == AgentState.restoring
                    ? 'Checking models…'
                    : preference?.model.name ??
                          (transfer == null ? 'Choose model' : 'Transferring…'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 7),
            const Icon(LucideIcons.chevronDown, size: 15),
          ],
        ),
      ),
    );
  }
}

class _PhotoPreview extends StatelessWidget {
  const _PhotoPreview({required this.photo, required this.onRemove});
  final PhotoAttachment photo;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: 1,
    child: Stack(
      fit: StackFit.expand,
      children: [
        ChatPhoto(photo.bytes, thumbnail: true),
        Positioned(
          top: 2,
          right: 2,
          child: IconButton.filledTonal(
            style: IconButton.styleFrom(
              minimumSize: const Size.square(28),
              fixedSize: const Size.square(28),
              padding: EdgeInsets.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            tooltip: 'Remove photo',
            onPressed: onRemove,
            icon: const Icon(LucideIcons.x, size: 16),
          ),
        ),
      ],
    ),
  );
}
