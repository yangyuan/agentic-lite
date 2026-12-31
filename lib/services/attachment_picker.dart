import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';

import '../application/composer.dart';
import '../model/attachments.dart';

/// Platform-dependent pickers terminate here. A model is exposed as a stream
/// so selecting one never copies the whole file into a Dart byte array.
final class DeviceAttachmentPicker implements AttachmentPicker {
  const DeviceAttachmentPicker();

  @override
  Future<PhotoAttachment?> pickPhoto() async {
    final photo = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 2048,
      maxHeight: 2048,
    );
    if (photo == null) return null;
    return PhotoAttachment(name: photo.name, bytes: await photo.readAsBytes());
  }

  @override
  Future<TextAttachment?> pickText() async {
    const limit = 32 * 1024;
    const invalid = FormatException(
      'Choose a readable UTF-8 text file up to 32 KB.',
    );
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['txt', 'md', 'csv', 'json', 'log'],
      withReadStream: true,
      withData: false,
    );
    if (result == null) return null;
    final file = result.files.single;
    final stream = file.readStream;
    if (file.size > limit || stream == null) throw invalid;
    final bytes = <int>[];
    await for (final chunk in stream) {
      if (bytes.length + chunk.length > limit) throw invalid;
      bytes.addAll(chunk);
    }
    return TextAttachment(name: file.name, text: utf8.decode(bytes));
  }

  @override
  Future<ModelAttachment?> pickModel(String name) async {
    final result = await FilePicker.pickFiles(
      dialogTitle: 'Import $name',
      withReadStream: true,
      withData: false,
    );
    if (result == null) return null;
    final file = result.files.single;
    final stream = file.readStream;
    if (!file.name.toLowerCase().endsWith('.litertlm') ||
        file.size == 0 ||
        stream == null) {
      throw const FormatException('Choose a readable .litertlm model.');
    }
    return ModelAttachment(bytes: stream, length: file.size);
  }
}
