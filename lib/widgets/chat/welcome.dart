import 'dart:math' as math;

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

class Welcome extends StatelessWidget {
  const Welcome({super.key, required this.compact, required this.temporary});
  final bool compact;
  final bool temporary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!compact) ...[
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: AspectRatio(
              aspectRatio: 400 / 148,
              child: RepaintBoundary(
                child: CustomPaint(painter: _Landscape(theme.colorScheme)),
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        Text(
          temporary ? 'Temporary chat' : 'How can I help?',
          style: theme.textTheme.headlineLarge?.copyWith(
            letterSpacing: -1.3,
            fontSize: compact || MediaQuery.sizeOf(context).width < 600
                ? 29
                : 37,
            fontWeight: FontWeight.w700,
          ),
          textAlign: TextAlign.center,
        ),
        if (temporary)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'This chat won’t appear in your history.',
              style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
              textAlign: TextAlign.center,
            ),
          ),
        SizedBox(height: compact ? 16 : 28),
      ],
    );
  }
}

class Starters extends StatelessWidget {
  const Starters({super.key, required this.onSelected});
  final ValueChanged<String> onSelected;
  static const _items = [
    (
      LucideIcons.lightbulb,
      0xFFD78B24,
      'Brainstorm',
      'Brainstorm five creative ideas for ',
    ),
    (
      LucideIcons.penLine,
      null,
      'Help me write',
      'Help me write a clear, friendly email about ',
    ),
    (
      LucideIcons.codeXml,
      0xFF3480CF,
      'Code',
      'Explain the following code and suggest improvements.\n\n',
    ),
    (
      LucideIcons.map,
      0xFF198A7D,
      'Plan a trip',
      'Plan a three-day trip with a relaxed itinerary for ',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 10,
      runSpacing: 8,
      children: [
        for (final (icon, color, label, prompt) in _items)
          OutlinedButton.icon(
            icon: Icon(
              icon,
              size: 17,
              color: color == null
                  ? colors.primary
                  : colors.brightness == Brightness.light
                  ? Color(color)
                  : Color.lerp(Color(color), Colors.white, 0.35),
            ),
            label: Text(label),
            style: OutlinedButton.styleFrom(
              shape: const StadiumBorder(),
              padding: const EdgeInsets.symmetric(horizontal: 15),
              foregroundColor: colors.onSurfaceVariant,
              minimumSize: const Size(0, 40),
              visualDensity: VisualDensity.standard,
              textStyle: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(fontWeight: FontWeight.w500),
            ),
            onPressed: () => onSelected(prompt),
          ),
      ],
    );
  }
}

/// Paint the landscape at the rendered size with the current accent.
/// The sun stays warm while the ridges fade toward the surface color.
class _Landscape extends CustomPainter {
  const _Landscape(this.colors);
  final ColorScheme colors;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 400);
    final dark = colors.brightness == Brightness.dark;
    final ground = colors.surfaceContainerLowest;
    final ink = colors.primary;
    Color wash(double day, double night) =>
        Color.lerp(ground, ink, dark ? night : day)!;
    Color shade(double day, double night) =>
        dark ? wash(0, night) : Color.lerp(ink, Colors.black, day)!;
    final glow = dark
        ? Color.lerp(ink, const Color(0xFFFFA16F), .55)!
        : const Color(0xFFFFE3CE);
    final paint = Paint();
    void shape(List<double> points, Color color) {
      final path = Path()..moveTo(points[0], points[1]);
      for (var i = 2; i < points.length; i += 2) {
        path.lineTo(points[i], points[i + 1]);
      }
      canvas.drawPath(path..close(), Paint()..color = color);
    }

    void line(double x, double y, double w, Color color, [double h = 1.5]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, y, w, h),
          Radius.circular(h / 2),
        ),
        Paint()..color = color,
      );
    }

    const sky = Rect.fromLTWH(41, 1, 318, 144);
    paint.shader = RadialGradient(
      colors: [
        glow.withValues(alpha: dark ? .37 : 1),
        glow.withValues(alpha: dark ? .16 : .39),
        glow.withValues(alpha: 0),
      ],
      stops: const [0, .40, 1],
      radius: .54,
    ).createShader(sky);
    canvas.drawOval(sky, paint);
    const sun = Rect.fromLTWH(177, 19, 67, 67);
    paint.shader = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: dark
          ? const [Color(0xFFFFBB91), Color(0xFFF88C8F)]
          : const [Color(0xFFFF926B), Color(0xFFFFD29E)],
    ).createShader(sun);
    canvas.drawOval(sun, paint);

    final cloud = Color.lerp(ground, glow, dark ? .29 : .9)!;
    line(115, 32, 44, cloud, 2.5);
    line(140, 26, 28, cloud);
    line(233, 39, 70, cloud, 2.5);
    line(281, 46, 44, cloud);
    line(73, 56, 42, cloud);
    final far = wash(.28, .34);
    shape([
      34,
      97,
      75,
      76,
      92,
      80,
      124,
      57,
      142,
      65,
      163,
      54,
      194,
      75,
      216,
      64,
      223,
      65,
      251,
      45,
      276,
      67,
      297,
      60,
      321,
      82,
      372,
      103,
      188,
      112,
    ], far);
    final light = wash(.44, .55);
    shape([
      23,
      107,
      75,
      84,
      98,
      70,
      115,
      74,
      157,
      39,
      171,
      55,
      179,
      56,
      203,
      79,
      214,
      87,
      248,
      99,
      160,
      112,
    ], light);
    shape([
      157,
      39,
      171,
      55,
      179,
      56,
      203,
      79,
      214,
      87,
      248,
      99,
      171,
      90,
      147,
      71,
      158,
      66,
      151,
      60,
    ], wash(.68, .44));
    final snow = wash(.09, .94);
    shape([
      122,
      68,
      157,
      39,
      171,
      55,
      179,
      56,
      185,
      64,
      167,
      56,
      164,
      60,
      157,
      51,
      145,
      60,
      147,
      54,
    ], snow);
    shape([
      198,
      100,
      232,
      76,
      248,
      72,
      280,
      50,
      293,
      63,
      302,
      64,
      330,
      93,
      364,
      108,
      234,
      112,
    ], wash(.57, .49));
    shape([
      198,
      100,
      232,
      76,
      248,
      72,
      280,
      50,
      268,
      68,
      278,
      73,
      260,
      91,
      243,
      101,
    ], wash(.8, .36));
    shape([
      248,
      72,
      280,
      50,
      293,
      63,
      302,
      64,
      310,
      73,
      291,
      66,
      278,
      59,
      275,
      64,
      269,
      62,
    ], snow);
    final middle = wash(.81, .33);
    shape([
      4,
      112,
      42,
      97,
      61,
      90,
      86,
      94,
      115,
      81,
      135,
      85,
      164,
      96,
      212,
      107,
      199,
      118,
      79,
      117,
    ], middle);
    shape([
      182,
      115,
      241,
      94,
      252,
      97,
      285,
      82,
      300,
      87,
      322,
      83,
      342,
      93,
      395,
      110,
      313,
      114,
    ], wash(.93, .28));

    final water = wash(.21, .21);
    line(45, 108, 314, water, 8);
    line(91, 117, 218, water, 5);
    line(122, 123, 158, water, 4);
    line(172, 129, 67, water, 3);
    line(194, 135, 30, water);
    line(185, 111, 49, const Color(0xFFFFCAA7), 2);
    line(196, 116, 33, const Color(0xFFFFAF87), 2);
    line(190, 121, 19, const Color(0xFFFFCAAD), 1.8);
    line(203, 126, 16, const Color(0xFFFFB392));
    line(244, 119, 25, middle);
    line(133, 113, 41, light);
    line(289, 116, 45, light);
    line(69, 119, 35, far);
    line(143, 132, 17, far);

    final deep = shade(.18, .17);
    final pine = shade(.41, .11);
    void tree(double x, double base, double h, Color color) {
      canvas.save();
      canvas.translate(x, base);
      canvas.scale(h / 30);
      shape([
        0,
        -30,
        4,
        -17,
        2,
        -18,
        6,
        -9,
        3,
        -10,
        8,
        0,
        -8,
        0,
        -3,
        -10,
        -6,
        -9,
        -2,
        -18,
        -4,
        -17,
      ], color);
      canvas.restore();
    }

    final random = math.Random(27);
    for (var i = 0; i < 48; i++) {
      final x = 42 + i * 2.35;
      final y = 105 - 10 * math.sin(math.pi * i / 48);
      tree(x, y + 3, 4 + random.nextDouble() * 11, deep);
      tree(408 - x, y + 1, 4 + random.nextDouble() * 9, deep);
    }
    shape([
      16,
      111,
      45,
      103,
      100,
      93,
      156,
      104,
      184,
      109,
      156,
      111,
      40,
      112,
    ], deep);
    shape([241, 108, 283, 98, 328, 95, 367, 103, 389, 110, 261, 111], deep);
    for (final (x, y, h) in const [
      (48, 109, 24),
      (61, 108, 43),
      (76, 108, 29),
      (91, 109, 51),
      (108, 110, 36),
      (120, 110, 17),
      (310, 109, 22),
      (325, 109, 33),
      (336, 109, 23),
      (352, 109, 40),
      (365, 109, 19),
    ]) {
      tree(x.toDouble(), y.toDouble(), h.toDouble(), pine);
    }
    shape([23, 111, 62, 104, 82, 106, 105, 102, 149, 112, 57, 113], pine);
    shape([272, 112, 329, 103, 372, 108, 382, 111], pine);

    final birds = Paint()
      ..color = colors.onSurfaceVariant
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    for (final (x, y, z) in const [
      (257.0, 22.0, 1.0),
      (277.0, 14.0, .72),
      (287.0, 29.0, .58),
    ]) {
      canvas.save();
      canvas.translate(x, y);
      canvas.scale(z);
      canvas.drawPath(
        Path()
          ..moveTo(-7, -3)
          ..quadraticBezierTo(-2, -3, 0, 1)
          ..quadraticBezierTo(3, -4, 8, -4),
        birds,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_Landscape oldDelegate) => oldDelegate.colors != colors;
}
