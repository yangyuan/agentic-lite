import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../model/appearance.dart';

const maxChatWidth = 760.0;

ThemeData appTheme(Brightness brightness, {Color accent = defaultAccent}) {
  final dark = brightness == Brightness.dark;
  final saturation = HSVColor.fromColor(accent).saturation;
  final palette = ColorScheme.fromSeed(
    seedColor: accent,
    brightness: brightness,
    dynamicSchemeVariant: switch (saturation) {
      < 0.06 => DynamicSchemeVariant.monochrome,
      > 0.55 => DynamicSchemeVariant.vibrant,
      _ => DynamicSchemeVariant.tonalSpot,
    },
  );
  // Let the hue tint surfaces lightly without changing the text contrast
  // for very bright or dark custom seeds.
  final canvas = palette.surfaceContainerLowest;
  Color tint(Color tone, double amount) => Color.lerp(canvas, tone, amount)!;
  final colors = palette.copyWith(
    surface: dark ? palette.surfaceContainerLow : canvas,
    surfaceContainerLow: tint(palette.surfaceContainerLow, dark ? 0.9 : 0.65),
    surfaceContainer: tint(palette.surfaceContainer, 0.85),
    primaryContainer: tint(palette.primary, dark ? 0.24 : 0.12),
    onPrimaryContainer: Color.lerp(palette.onSurface, palette.primary, .42),
    outline: Color.lerp(palette.outline, palette.onSurfaceVariant, 0.48),
    outlineVariant: tint(palette.outlineVariant, dark ? 0.65 : 0.48),
  );
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
  final theme = ThemeData(
    colorScheme: colors,
    brightness: brightness,
    fontFamily: 'DM Sans',
    scaffoldBackgroundColor: colors.surfaceContainerLowest,
    splashFactory: NoSplash.splashFactory,
    dividerTheme: DividerThemeData(color: colors.outlineVariant, space: 1),
    tooltipTheme: const TooltipThemeData(
      waitDuration: Duration(milliseconds: 450),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: colors.onSurfaceVariant,
        iconSize: 19,
        shape: shape,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(shape: shape),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: shape,
        minimumSize: const Size(48, 44),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: shape,
        minimumSize: const Size(48, 44),
        side: BorderSide(color: colors.outlineVariant),
        foregroundColor: colors.onSurface,
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      elevation: 6,
      shadowColor: Colors.black26,
      color: colors.surface,
      surfaceTintColor: Colors.transparent,
      shape: shape,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: colors.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: colors.outlineVariant),
      ),
      hintStyle: TextStyle(color: colors.outline),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: shape,
    ),
  );
  return theme.copyWith(
    textTheme: theme.textTheme.copyWith(
      titleLarge: theme.textTheme.titleLarge?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -0.6,
      ),
      titleMedium: theme.textTheme.titleMedium?.copyWith(
        fontWeight: FontWeight.w600,
        letterSpacing: -0.2,
      ),
      bodyLarge: theme.textTheme.bodyLarge?.copyWith(
        letterSpacing: 0,
        height: 1.55,
      ),
      bodyMedium: theme.textTheme.bodyMedium?.copyWith(
        letterSpacing: 0,
        height: 1.45,
      ),
      labelLarge: theme.textTheme.labelLarge?.copyWith(
        fontWeight: FontWeight.w600,
        letterSpacing: 0,
      ),
      labelMedium: theme.textTheme.labelMedium?.copyWith(letterSpacing: 0),
    ),
  );
}

class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 32});
  final double size;

  @override
  Widget build(BuildContext context) => SvgPicture.asset(
    'assets/brand/agentic-lite.svg',
    width: size,
    height: size,
    colorFilter: ColorFilter.mode(
      Theme.of(context).colorScheme.primary,
      BlendMode.srcIn,
    ),
    excludeFromSemantics: true,
  );
}

Future<void> copyText(BuildContext context, String value) async {
  try {
    await Clipboard.setData(ClipboardData(text: value));
    if (context.mounted) notice(context, 'Copied to clipboard');
  } catch (_) {
    if (context.mounted) notice(context, 'Clipboard unavailable.');
  }
}

void notice(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(text), duration: const Duration(seconds: 3)),
    );
}
