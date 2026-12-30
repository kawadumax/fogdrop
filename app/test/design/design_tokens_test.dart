// Checks the design tokens themselves: the spacing scale, that every theme
// carries AppColors, and that text colors stay readable on every palette in
// light and dark mode.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/theme/app_palette.dart';
import 'package:fogdrop/theme/design_tokens.dart';

double _luminance(Color c) {
  double channel(double v) =>
      v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b);
}

double _contrast(Color a, Color b) {
  final la = _luminance(a);
  final lb = _luminance(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void main() {
  test('spacing steps are multiples of 4 (2 is for chips only)', () {
    for (final step in AppSpace.scale) {
      if (step == AppSpace.xxs) continue;
      expect(step % 4, 0, reason: '$step is not on the 4px grid');
    }
  });

  test('text styles use only the two allowed weights', () {
    for (final style in [
      AppText.badge,
      AppText.caption,
      AppText.body,
      AppText.content,
      AppText.title,
      AppText.code,
    ]) {
      expect([AppWeight.regular, AppWeight.medium], contains(style.fontWeight));
    }
  });

  test('code uses the bundled monospace face, not the platform name', () {
    expect(AppText.code.fontFamily, AppText.monoFamily);
    expect(AppText.monoFamily, isNot('monospace'));
  });

  for (final palette in AppPalette.values) {
    for (final brightness in Brightness.values) {
      final name = '${palette.id} ${brightness.name}';

      test('$name theme carries AppColors', () {
        final theme = buildAppTheme(palette, brightness);
        expect(theme.extension<AppColors>(), isNotNull);
      });

      test('$name text is readable on pages and cards (WCAG AA 4.5:1)', () {
        final colors = buildAppTheme(
          palette,
          brightness,
        ).extension<AppColors>()!;
        for (final (label, fg) in [
          ('text', colors.text),
          ('textSecondary', colors.textSecondary),
          ('tagText on tag', colors.tagText),
          ('text on code', colors.text),
        ]) {
          final backgrounds = label.startsWith('tag')
              ? [colors.tagBackground]
              : label.endsWith('code')
              ? [colors.codeBackground]
              : [colors.page, colors.card];
          for (final bg in backgrounds) {
            expect(
              _contrast(fg, bg),
              greaterThanOrEqualTo(4.5),
              reason: '$label on $bg in $name',
            );
          }
        }
      });
    }
  }
}
