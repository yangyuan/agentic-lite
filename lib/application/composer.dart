import 'package:flutter/foundation.dart';

import '../model/attachments.dart';

export '../model/attachments.dart'
    show PhotoAttachment, AudioAttachment, TextAttachment;

abstract interface class AttachmentPicker {
  Future<TextAttachment?> pickText();
  Future<PhotoAttachment?> pickPhoto();
  Future<ModelAttachment?> pickModel(String name);
}

abstract interface class Composer implements Listenable {
  List<PhotoAttachment> get photoAttachments;
  bool get recording;
  bool get processing;
  Future<void> process(Future<void> Function() operation);
  Future<TextAttachment?> pickText();
  Future<void> pickPhoto();
  void addPhotoAttachment(PhotoAttachment attachment);
  void removePhotoAttachment(PhotoAttachment attachment);
  void replacePhotos(List<PhotoAttachment> photos);
  Future<void> startRecording();
  Future<AudioAttachment?> stopRecording({bool discard = false});
  Future<void> cancelRecording();
}
