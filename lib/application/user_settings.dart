import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';

import '../model/appearance.dart';

abstract interface class UserSettings implements Listenable {
  static const tokenLimits = [256, 512, 1024, 2048, 4096];

  bool get loading;
  AppearanceMode get theme;
  Color get accent;
  String get instruction;
  int? get maxTokens;
  bool get sendOnEnter;

  Future<void> save({
    required AppearanceMode theme,
    Color? accent,
    required String instruction,
    required int? maxTokens,
    required bool sendOnEnter,
  });
  Future<void> setTheme(AppearanceMode mode);
}
