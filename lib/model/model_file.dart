/// Identity of an immutable model file, as published by its repository.
final class ModelFile {
  const ModelFile({
    required this.repository,
    required this.revision,
    required this.name,
    required this.bytes,
    required this.sha256,
  });

  final String repository;
  final String revision;
  final String name;
  final int bytes;
  final String sha256;

  String get url =>
      'https://huggingface.co/$repository/resolve/$revision/$name';
}
