import 'dart:typed_data';

class PhotoAttachment {
  const PhotoAttachment({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;
}

class AudioAttachment {
  const AudioAttachment({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;
}

class TextAttachment {
  const TextAttachment({required this.name, required this.text});

  final String name;
  final String text;
}

class ModelAttachment {
  const ModelAttachment({required this.bytes, required this.length});

  final Stream<List<int>> bytes;
  final int length;
}
