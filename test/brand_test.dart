@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // SHA-256 of the six outline path strings from agentic-app-icon-v14.svg
  // in left-wing, body, right-wing order, joined by '|'.
  const original =
      '2835531974d802c2efaae92c3d4a6a3b11acee33d4891025f21135f91e87972b';
  const asset = 'assets/brand/agentic-lite.svg';

  test('all SVG variants preserve the six original skeleton paths', () {
    for (final path in [
      asset,
      'web/icon.svg',
      'web/icon-maskable.svg',
      'assets/brand/AppIcon.icon/Assets/Bird.svg',
      'ios/Runner/Assets.xcassets/LaunchImage.imageset/LaunchImage.svg',
    ]) {
      final svg = XmlDocument.parse(File(path).readAsStringSync());
      final mark = svg
          .findAllElements('g')
          .singleWhere((g) => g.getAttribute('id') == 'mark');
      final lines = mark
          .findAllElements('path')
          .map((p) => p.getAttribute('d')!)
          .toList();
      expect(lines, hasLength(6));
      expect(sha256.convert(utf8.encode(lines.join('|'))).toString(), original);
      expect(svg.rootElement.getAttribute('fill'), 'none');
      for (final decoration in [
        'linearGradient',
        'radialGradient',
        'image',
        'filter',
      ]) {
        expect(svg.findAllElements(decoration), isEmpty);
      }
    }
  });

  test('the Android vector uses the same skeleton', () {
    final vector = XmlDocument.parse(
      File('android/app/src/main/res/drawable/agentic_bird.xml')
          .readAsStringSync(),
    );
    final paths = vector
        .findAllElements('path')
        .map((path) => path.getAttribute('android:pathData')!);
    expect(sha256.convert(utf8.encode(paths.join('|'))).toString(), original);
  });

  test(
    'the Flutter SVG renderer keeps the front wing open and masks rear folds',
    () async {
      final info = await vg.loadPicture(
        SvgStringLoader(File(asset).readAsStringSync()),
        null,
      );
      addTearDown(info.picture.dispose);
      final image = await info.picture.toImage(
        info.size.width.round(),
        info.size.height.round(),
      );
      addTearDown(image.dispose);
      final bytes = (await image.toByteData())!;
      int alpha(num x, num y) {
        final pixelX = ((x + 37.204) * image.width / 1088).round();
        final pixelY = ((y + 11) * image.height / 1088).round();
        return bytes.getUint8((pixelY * image.width + pixelX) * 4 + 3);
      }

      expect(alpha(333, 145), greaterThan(200), reason: 'leading edge');
      expect(
        alpha(463, 369),
        greaterThan(200),
        reason: 'visible right-wing fold',
      );
      expect(
        alpha(510, 486),
        0,
        reason: 'body edge occluded by the right wing',
      );
      expect(alpha(0, 0), 0, reason: 'transparent canvas');
    },
  );
}
