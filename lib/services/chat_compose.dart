import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:record/record.dart';

import '../application/composer.dart';
import 'attachment_picker.dart';

export '../model/attachments.dart' show PhotoAttachment, AudioAttachment;

class ChatComposeService extends ChangeNotifier implements Composer {
  ChatComposeService({
    this._recorder,
    this._picker = const DeviceAttachmentPicker(),
  });

  final AttachmentPicker _picker;

  @override
  Future<TextAttachment?> pickText() => _picker.pickText();

  @override
  Future<void> pickPhoto() async {
    final photo = await _picker.pickPhoto();
    if (!_disposed && photo != null) addPhotoAttachment(photo);
  }

  static const _audioSampleRate = 16000;
  static const _audioChannels = 1;
  static const _audioBitsPerSample = 16;

  AudioRecorder? _recorder;
  AudioRecorder get _audioRecorder => _recorder ??= AudioRecorder();

  void _releaseRecorder() {
    // The plugin serializes disposal behind its other calls. A hung start
    // or stop must not make cleanup block the composer for a second time.
    final recorder = _recorder;
    _recorder = null;
    recorder?.dispose().ignore();
  }

  final List<PhotoAttachment> _photoAttachments = [];
  final BytesBuilder _recordedAudio = BytesBuilder(copy: false);
  StreamSubscription<Uint8List>? _audioStreamSubscription;
  bool _recording = false;
  bool _processing = false;
  bool _disposed = false;
  Object? _streamError;

  @override
  List<PhotoAttachment> get photoAttachments =>
      List.unmodifiable(_photoAttachments);
  @override
  bool get recording => _recording;
  @override
  bool get processing => _processing;

  // File pickers and microphone permission prompts outlive button presses.
  // Keep their results attached to the conversation that requested them.
  @override
  Future<void> process(Future<void> Function() operation) async {
    if (_processing || _disposed) return;
    _processing = true;
    notifyListeners();
    try {
      await operation();
    } finally {
      _processing = false;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void addPhotoAttachment(PhotoAttachment attachment) {
    _photoAttachments.add(attachment);
    notifyListeners();
  }

  @override
  void removePhotoAttachment(PhotoAttachment attachment) {
    _photoAttachments.remove(attachment);
    notifyListeners();
  }

  @override
  Future<void> startRecording() async {
    if (_recording || _disposed) return;
    final recorder = _audioRecorder;
    if (!await recorder.hasPermission()) {
      throw StateError('Microphone permission is required.');
    }
    if (_disposed) return;
    _recordedAudio.clear();
    _streamError = null;
    const config = RecordConfig(
      encoder: AudioEncoder.pcm16bits,
      sampleRate: _audioSampleRate,
      numChannels: _audioChannels,
    );
    // The permission prompt belongs to the user. Only time the device call.
    final Stream<Uint8List> stream;
    try {
      stream = await recorder
          .startStream(config)
          .timeout(const Duration(seconds: 10));
    } catch (_) {
      _releaseRecorder();
      rethrow;
    }
    if (_disposed) return;
    _audioStreamSubscription = stream.listen(
      _recordedAudio.add,
      onError: (Object error) => _streamError = error,
      onDone: () => _audioStreamSubscription = null,
    );
    _recording = true;
    notifyListeners();
  }

  @override
  Future<AudioAttachment?> stopRecording({bool discard = false}) async {
    if (!_recording) return null;
    try {
      await _audioRecorder.stop().timeout(const Duration(seconds: 4));
      if (discard || _disposed) return null;
      if (_streamError case final error?) throw error;
      final pcmBytes = _recordedAudio.takeBytes();
      if (pcmBytes.isEmpty) return null;
      return AudioAttachment(
        name: 'voice.wav',
        bytes: _wavBytesFromPcm(pcmBytes),
      );
    } catch (_) {
      _releaseRecorder();
      rethrow;
    } finally {
      _recording = false;
      _audioStreamSubscription?.cancel().ignore();
      _audioStreamSubscription = null;
      _recordedAudio.clear();
      if (!_disposed) notifyListeners();
    }
  }

  @override
  Future<void> cancelRecording() async {
    await stopRecording(discard: true);
  }

  @override
  void replacePhotos(List<PhotoAttachment> photos) {
    if (_photoAttachments.isEmpty && photos.isEmpty) return;
    _photoAttachments
      ..clear()
      ..addAll(photos);
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _audioStreamSubscription?.cancel().ignore();
    _releaseRecorder();
    _recordedAudio.clear();
    super.dispose();
  }

  Uint8List _wavBytesFromPcm(Uint8List pcmBytes) {
    final byteRate =
        _audioSampleRate * _audioChannels * _audioBitsPerSample ~/ 8;
    final blockAlign = _audioChannels * _audioBitsPerSample ~/ 8;
    final header = ByteData(44);

    _writeAscii(header, 0, 'RIFF');
    header.setUint32(4, 36 + pcmBytes.length, Endian.little);
    _writeAscii(header, 8, 'WAVE');
    _writeAscii(header, 12, 'fmt ');
    header.setUint32(16, 16, Endian.little);
    header.setUint16(20, 1, Endian.little);
    header.setUint16(22, _audioChannels, Endian.little);
    header.setUint32(24, _audioSampleRate, Endian.little);
    header.setUint32(28, byteRate, Endian.little);
    header.setUint16(32, blockAlign, Endian.little);
    header.setUint16(34, _audioBitsPerSample, Endian.little);
    _writeAscii(header, 36, 'data');
    header.setUint32(40, pcmBytes.length, Endian.little);

    return Uint8List(header.lengthInBytes + pcmBytes.length)
      ..setAll(0, header.buffer.asUint8List())
      ..setAll(header.lengthInBytes, pcmBytes);
  }

  void _writeAscii(ByteData data, int offset, String value) {
    for (var index = 0; index < value.length; index++) {
      data.setUint8(offset + index, value.codeUnitAt(index));
    }
  }
}
