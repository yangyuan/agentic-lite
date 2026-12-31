import 'dart:convert';
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../application/user_settings.dart';
import '../model/appearance.dart';

class Preferences extends ChangeNotifier implements UserSettings {
  Preferences(this._storage, {this._key = 'settings'});

  final SharedPreferencesAsync _storage;
  final String _key;
  bool _disposed = false;
  bool _loading = false;
  AppearanceMode _theme = AppearanceMode.system;
  Color _accent = defaultAccent;
  String _instruction = '';
  int? _maxTokens;
  bool _sendOnEnter = true;

  @override
  bool get loading => _loading;
  @override
  AppearanceMode get theme => _theme;
  @override
  Color get accent => _accent;
  @override
  String get instruction => _instruction;
  @override
  int? get maxTokens => _maxTokens;
  @override
  bool get sendOnEnter => _sendOnEnter;

  Future<void> load() async {
    _loading = true;
    try {
      final raw = await _storage
          .getString(_key)
          .timeout(const Duration(seconds: 20));
      if (!_disposed) _restore(raw);
    } finally {
      _loading = false;
      if (!_disposed) notifyListeners();
    }
  }

  void _restore(String? raw) {
    if (raw == null) return;
    final data = jsonDecode(raw);
    if (data is! Map) return;
    _theme =
        AppearanceMode.values
            .where((m) => m.name == data['theme'])
            .firstOrNull ??
        AppearanceMode.system;
    if (data['accent'] case final String hex) {
      _accent = parseAccent(hex) ?? defaultAccent;
    }
    if (data['instruction'] case final String text) _instruction = text;
    if (data['maxTokens'] case final int limit
        when UserSettings.tokenLimits.contains(limit)) {
      _maxTokens = limit;
    }
    if (data['sendOnEnter'] case final bool enabled) _sendOnEnter = enabled;
  }

  @override
  Future<void> save({
    required AppearanceMode theme,
    Color? accent,
    required String instruction,
    required int? maxTokens,
    required bool sendOnEnter,
  }) async {
    await _storage.setString(
      _key,
      jsonEncode({
        'theme': theme.name,
        'accent': hexColor(accent ?? _accent),
        'instruction': instruction.trim(),
        'maxTokens': maxTokens,
        'sendOnEnter': sendOnEnter,
      }),
    );
    _theme = theme;
    _accent = accent ?? _accent;
    _instruction = instruction.trim();
    _maxTokens = maxTokens;
    _sendOnEnter = sendOnEnter;
    if (!_disposed) notifyListeners();
  }

  @override
  Future<void> setTheme(AppearanceMode mode) => save(
    theme: mode,
    instruction: _instruction,
    maxTokens: _maxTokens,
    sendOnEnter: _sendOnEnter,
  );

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
