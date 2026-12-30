import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const _fullJapaneseFontAsset = 'assets/fonts/FogdropJapanese-Full-ce789058.otf';
const _fullJapaneseFontFamily = 'Fogdrop Japanese Full';
const appJapaneseFontFamily = 'Fogdrop Japanese';

/// Whether this platform draws Japanese with Fogdrop's bundled Noto CJK.
///
/// Android and iOS already have a Japanese system face (Noto Sans CJK,
/// Hiragino) that follows the locale, and looking through the bundled faces
/// first made text layout slower on a phone. Web cannot rely on the browser's
/// fonts, and Windows and Linux can pick Chinese forms of shared Han
/// characters, so they keep the bundled face.
bool get appBundlesJapaneseFont =>
    kIsWeb ||
    switch (defaultTargetPlatform) {
      TargetPlatform.android || TargetPlatform.iOS => false,
      _ => true,
    };

/// The Japanese faces put after a style's own font, or none where the OS
/// font is used (see [appBundlesJapaneseFont]).
List<String> get appJapaneseFontFallbacks => appBundlesJapaneseFont
    ? const [appJapaneseFontFamily, _fullJapaneseFontFamily]
    : const [];

Future<void>? _fullJapaneseFontLoad;
bool _fullJapaneseFontScheduled = false;

/// Native app startup can register the local body font immediately. On Web
/// the same loader is started only once the Japanese UI has painted.
Future<void> loadFullJapaneseFont() =>
    _fullJapaneseFontLoad ??= _loadFullFont();

Future<void> _loadFullFont() async {
  try {
    final loader = FontLoader(_fullJapaneseFontFamily)
      ..addFont(rootBundle.load(_fullJapaneseFontAsset));
    await loader.load();
  } catch (_) {
    // A missing or interrupted font download never blocks typing.
    // The startup face and platform fallbacks remain available.
    debugPrint('Fogdrop Japanese body font could not load.');
  }
}

void _scheduleFullJapaneseFont() {
  if (_fullJapaneseFontScheduled || _fullJapaneseFontLoad != null) return;
  _fullJapaneseFontScheduled = true;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(loadFullJapaneseFont());
  });
}

/// Flutter Web chooses platform Han fallbacks from the browser locale, which
/// can differ from the language selected in Fogdrop. Register our Japanese
/// glyphs explicitly, leaving the primary Latin/monospace face unchanged.

TextStyle appDocumentLocaleStyle(TextStyle style, Locale? locale) {
  if (locale?.languageCode != 'ja') return style;
  return style.copyWith(
    locale: locale,
    fontFamilyFallback: [
      ...appJapaneseFontFallbacks,
      ...?style.fontFamilyFallback?.where(
        (name) => !appJapaneseFontFallbacks.contains(name),
      ),
    ],
  );
}

/// Reads the locale already resolved by MaterialApp, including System mode
/// and live language changes, then applies the font inside the navigator so
/// every route and dialog uses the same Japanese fallback.
Widget buildAppTypography(BuildContext context, Widget? child) {
  final locale = Localizations.localeOf(context);
  final theme = Theme.of(context);
  // The language is read at run time, so the Japanese setting follows the
  // app's own language choice, not the build.
  final useJapaneseFont = locale.languageCode == 'ja' && appBundlesJapaneseFont;
  if (useJapaneseFont) _scheduleFullJapaneseFont();
  return Theme(
    data: useJapaneseFont
        ? theme.copyWith(
            textTheme: theme.textTheme.apply(
              fontFamilyFallback: appJapaneseFontFallbacks,
            ),
            primaryTextTheme: theme.primaryTextTheme.apply(
              fontFamilyFallback: appJapaneseFontFallbacks,
            ),
          )
        : theme,
    child: DefaultTextStyle.merge(
      style: appDocumentLocaleStyle(const TextStyle(), locale),
      child: child ?? const SizedBox.shrink(),
    ),
  );
}
