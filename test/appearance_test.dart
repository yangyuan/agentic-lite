import 'dart:convert';
import 'dart:math' as math;

import 'package:agentic/model/appearance.dart';
import 'package:agentic/services/preferences.dart';
import 'package:agentic/widgets/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support.dart';

void main() {
  setUp(resetPreferences);

  test(
    'existing settings keep their options when the accent is absent or invalid',
    () async {
      final store = SharedPreferencesAsync();
      for (final value in [null, '#xyz', 'ffff0000', false]) {
        await store.setString(
          'settings',
          jsonEncode({
            'theme': 'dark',
            'instruction': 'Keep it brief',
            'accent': ?value,
          }),
        );
        final prefs = Preferences(store);
        await prefs.load();
        expect(prefs.theme, AppearanceMode.dark);
        expect(prefs.instruction, 'Keep it brief');
        expect(prefs.accent, defaultAccent);
        prefs.dispose();
      }
    },
  );

  test(
    'six-digit RGB accepts pasted hex and survives changing the theme',
    () async {
      final store = SharedPreferencesAsync();
      final prefs = Preferences(store);
      final accent = parseAccent(' #bf5A10 ');
      expect(accent, const Color(0xFFBF5A10));
      expect(hexColor(accent!), 'BF5A10');
      expect(parseAccent('000006'), const Color(0xFF000006));
      for (final invalid in ['', '#abc', '###abc123', '00-123', '00000000']) {
        expect(parseAccent(invalid), isNull);
      }
      await prefs.save(
        theme: AppearanceMode.system,
        accent: accent,
        instruction: 'Hello',
        maxTokens: 512,
        sendOnEnter: false,
      );
      await prefs.setTheme(AppearanceMode.dark);
      final restored = Preferences(store);
      await restored.load();
      expect(restored.theme, AppearanceMode.dark);
      expect(restored.accent, accent);
      expect(restored.instruction, 'Hello');
      expect(restored.maxTokens, 512);
      expect(restored.sendOnEnter, isFalse);
      prefs.dispose();
      restored.dispose();
    },
  );

  for (final mode in Brightness.values) {
    test('preset and custom colors keep text readable in ${mode.name} mode', () {
      final distinct = <Color>{};
      for (final seed in [
        ...accentChoices.values,
        Colors.black,
        Colors.white,
        const Color(0xff00ff00),
        const Color(0xffffff00),
        const Color(0xff0000ff),
      ]) {
        final colors = appTheme(mode, accent: seed).colorScheme;
        if (accentChoices.containsValue(seed)) distinct.add(colors.primary);
        for (final (text, background) in [
          (colors.onPrimary, colors.primary),
          (colors.primary, colors.surface),
          (colors.onPrimaryContainer, colors.primaryContainer),
          (colors.onSurface, colors.primaryContainer),
          (colors.onSurfaceVariant, colors.surfaceContainerLow),
          (colors.outline, colors.surfaceContainerLow),
          (colors.outline, colors.surface),
        ]) {
          final a = text.computeLuminance();
          final b = background.computeLuminance();
          expect(
            (math.max(a, b) + .05) / (math.min(a, b) + .05),
            greaterThanOrEqualTo(4.5),
            reason:
                '${hexColor(seed)} with ${hexColor(text)} on ${hexColor(background)}',
          );
        }
      }
      expect(distinct, hasLength(accentChoices.length));
    });
  }
}
