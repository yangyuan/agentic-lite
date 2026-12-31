@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('dependencies point toward the app contracts and domain', () async {
    // main.dart is the composition root. The two outer layers may depend on
    // the same contracts, but must not reach through to each other.
    const allowed = {
      'model': {'model'},
      'application': {'application', 'model'},
      'agent': {'agent', 'model'},
      'services': {'services', 'agent', 'application', 'model'},
      'widgets': {'widgets', 'application', 'model'},
    };
    const plugins = {
      'litertlm',
      'web',
      'shared_preferences',
      'path_provider',
      'record',
      'file_picker',
      'image_picker',
    };
    final root = Directory('lib').absolute;
    final violations = <String>[];
    await for (final entry in root.list(recursive: true)) {
      if (entry is! File || !entry.path.endsWith('.dart')) continue;
      final name = entry.uri.toString().substring(root.uri.toString().length);
      if (name == 'main.dart') continue;
      final layer = name.split('/').first;
      final source = await entry.readAsString();
      for (final target in _directives(source)) {
        final uri = Uri.parse(target);
        final segments = uri.pathSegments;
        if (uri.scheme == 'package' && segments.first != 'agentic') {
          if (plugins.contains(segments.first) &&
              layer != 'services' &&
              layer != 'agent') {
            violations.add('$name depends on $target');
          }
          if (segments.first == 'material_ui' && layer != 'widgets') {
            violations.add('$name depends on $target');
          }
          continue;
        }
        if (uri.scheme == 'dart') continue;
        final destination = uri.scheme == 'package'
            ? segments[1]
            : Uri.parse(name).resolve(target).pathSegments.first;
        if (!(allowed[layer]?.contains(destination) ?? false)) {
          violations.add('$name depends on $target');
        }
      }
    }
    expect(violations, isEmpty);
  });
}

Iterable<String> _directives(String source) sync* {
  // Include re-exports and both sides of conditional imports.
  final directives = RegExp(
    r'^\s*(?:import|export)\s+([^;]+);',
    multiLine: true,
  );
  final paths = RegExp(r'''['"]([^'"]+)['"]''');
  for (final directive in directives.allMatches(source)) {
    for (final path in paths.allMatches(directive[1]!)) {
      yield path[1]!;
    }
  }
}
