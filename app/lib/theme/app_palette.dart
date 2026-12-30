import 'package:flutter/material.dart';

import 'design_tokens.dart';

/// Independent of ThemeMode. Explicit IDs are stable across display-name changes.
enum AppPalette {
  standard('standard'),
  coffee('coffee');

  const AppPalette(this.id);

  final String id;

  static AppPalette fromId(String? id) =>
      values.firstWhere((palette) => palette.id == id, orElse: () => standard);

  ColorScheme colors(Brightness brightness) => switch (this) {
    AppPalette.standard => _standard(brightness),
    AppPalette.coffee => _coffee(brightness),
  };
}

ColorScheme _standard(Brightness brightness) {
  const blue = Color(0xFF007AFF);
  // Preserve the existing Standard schemes, including the light primary override.
  return ColorScheme.fromSeed(
    seedColor: blue,
    primary: brightness == Brightness.light ? blue : null,
    brightness: brightness,
  );
}

ColorScheme _coffee(Brightness brightness) {
  const roast = Color(0xFF89563E);
  final seeded = ColorScheme.fromSeed(seedColor: roast, brightness: brightness);

  if (brightness == Brightness.light) {
    // Cream-colored paper, warm gray text, and a roasted-brown accent.
    return seeded.copyWith(
      primary: const Color(0xFF77452F),
      onPrimary: const Color(0xFFFFFFFF),
      surface: const Color(0xFFFFF8F0),
      surfaceBright: const Color(0xFFFFF8F0),
      surfaceDim: const Color(0xFFE8D9CB),
      surfaceContainerLowest: const Color(0xFFFFFCF8),
      surfaceContainerLow: const Color(0xFFFBF0E6),
      surfaceContainer: const Color(0xFFF5E8DC),
      surfaceContainerHigh: const Color(0xFFEFE0D3),
      surfaceContainerHighest: const Color(0xFFEADACC),
      onSurface: const Color(0xFF2E201A),
      onSurfaceVariant: const Color(0xFF604D43),
      outline: const Color(0xFF846F63),
    );
  }

  // Espresso surfaces and a caramel accent, rather than inverting the light version.
  return seeded.copyWith(
    primary: const Color(0xFFF4BF98),
    onPrimary: const Color(0xFF462617),
    surface: const Color(0xFF1B1411),
    surfaceBright: const Color(0xFF41332B),
    surfaceDim: const Color(0xFF1B1411),
    surfaceContainerLowest: const Color(0xFF140E0C),
    surfaceContainerLow: const Color(0xFF221915),
    surfaceContainer: const Color(0xFF291F1A),
    surfaceContainerHigh: const Color(0xFF342822),
    surfaceContainerHighest: const Color(0xFF3F3028),
    onSurface: const Color(0xFFF7E8DE),
    onSurfaceVariant: const Color(0xFFD7C1B4),
    outline: const Color(0xFFA88F82),
  );
}

ThemeData buildAppTheme(AppPalette palette, Brightness brightness) {
  final colorScheme = palette.colors(brightness);
  return ThemeData(
    // No fontFamily: the app bundles no Latin face, so the platform's own
    // (Roboto, Segoe UI, San Francisco) is used. Naming a font that is not
    // installed made every text layout look for it again on Android.
    colorScheme: colorScheme,
    useMaterial3: true,
    // Design tokens: see design_tokens.dart and documents/design-tokens.md.
    extensions: [AppColors.fromScheme(colorScheme)],
  );
}
