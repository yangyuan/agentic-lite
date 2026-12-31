import 'dart:ui' show Color;

enum AppearanceMode { system, light, dark }

typedef Appearance = ({AppearanceMode mode, Color accent});

// The original Agentic Lite seed is also the fallback for older preferences.
const defaultAccent = Color(0xFF3B6C62);
const accentChoices = {
  'Teal': defaultAccent,
  'Blue': Color(0xFF2464BD),
  'Indigo': Color(0xFF5654D4),
  'Rose': Color(0xFFB53667),
  'Amber': Color(0xFFB96012),
  'Graphite': Color(0xFF535353),
};

String hexColor(Color color) =>
    color.toARGB32().toRadixString(16).substring(2).toUpperCase();

Color? parseAccent(String value) {
  final rgb = value.trim().replaceFirst(RegExp(r'^#'), '');
  if (!RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(rgb)) return null;
  return Color(int.parse('ff$rgb', radix: 16));
}
