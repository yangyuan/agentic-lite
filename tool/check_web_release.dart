import 'dart:io';

// Check the actual directory that will be published. A stale output directory
// or the preview entry point must not silently become the deployed app.
void main(List<String> arguments) {
  final root = Directory(arguments.isEmpty ? 'build/web' : arguments.single);
  final js = File.fromUri(root.uri.resolve('main.dart.js')).readAsStringSync();
  final failures = <String>[];
  for (final asset in [
    'icon.svg',
    'icon-maskable.svg',
    'assets/assets/brand/agentic-lite.svg',
  ]) {
    final file = File.fromUri(root.uri.resolve(asset));
    if (!file.existsSync() || file.lengthSync() == 0) {
      failures.add('Missing Agentic Lite logo at $asset.');
    }
  }
  if (!js.contains('@litert-lm/core')) {
    failures.add('LiteRT-LM runtime reference missing.');
  }
  for (final marker in [
    'Mock model',
    'UI preview',
    'Sample replies',
    'Preview reply',
    'mock backend',
  ]) {
    if (js.contains(marker)) failures.add('Preview text found – $marker');
  }
  final raster = RegExp(
    r'\.(png|webp|jpe?g|bmp|gif|ico|avif)$',
    caseSensitive: false,
  );
  for (final entry in root.listSync(recursive: true, followLinks: false)) {
    if (entry is File && raster.hasMatch(entry.path)) {
      failures.add('Unexpected raster asset at ${entry.path}');
    }
  }
  if (failures.isNotEmpty) {
    stderr.writeln(failures.join('\n'));
    exitCode = 1;
  } else {
    stdout.writeln('Verified LiteRT-LM web release in ${root.path}.');
  }
}
