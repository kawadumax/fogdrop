import 'package:flutter/material.dart';

// Fogdrop design tokens (used by every screen, not only Fogs).
//
// Every spacing, corner radius, text size, font weight and color in the UI
// comes from this file (or from the ThemeData built in app_palette.dart).
// Widgets outside lib/theme/ must not write raw numbers or colors for these;
// test/design/design_rules_test.dart fails when they do.
// The rules and the reasons are in documents/design-tokens.md.
//
// Need a value that is not here? Add a named token here first, with a comment
// saying which part of the UI it is for, rather than writing the number inline.

/// Spacing scale (padding, margins and gaps). Steps of 4.
///
/// Roles:
/// - [xs] 4: between the parts of one thing (an icon and its label, a label
///   and its value).
/// - [sm] 8: between things placed side by side (chips, buttons in a row).
/// - [md] 12: between items in a list or timeline.
/// - [lg] 16: inside a card or sheet, and the page side margin.
/// - [xl] 24: between groups or sections.
/// - [xxl] 32: around a page's main block on wide screens.
///
/// [xxs] 2 is only for the inside of small chips and badges.
abstract final class AppSpace {
  static const double xxs = 2;
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;

  /// Every allowed spacing value, used by the token tests.
  static const List<double> scale = [xxs, xs, sm, md, lg, xl, xxl];
}

/// Corner radii, fixed by role.
abstract final class AppRadius {
  /// Buttons, text fields and code blocks.
  static const double control = 4;

  /// Cards and list boxes.
  static const double card = 4;

  /// Menus and popovers.
  static const double menu = 12;

  /// Bottom sheets and dialogs.
  static const double sheet = 16;

  /// The create buttons at the top of the desktop sidebar ("New Drop" and
  /// "Today's note"), which are wider and taller than an ordinary control.
  static const double sidebarAction = 8;

  static const BorderRadius controlAll = BorderRadius.all(
    Radius.circular(control),
  );
  static const BorderRadius cardAll = BorderRadius.all(Radius.circular(card));
  static const BorderRadius menuAll = BorderRadius.all(Radius.circular(menu));
  static const BorderRadius sheetAll = BorderRadius.all(Radius.circular(sheet));
  static const BorderRadius sidebarActionAll = BorderRadius.all(
    Radius.circular(sidebarAction),
  );
  static const BorderRadius sheetTop = BorderRadius.vertical(
    top: Radius.circular(sheet),
  );

  /// Tags and pills are fully rounded: use [StadiumBorder], not a number.
  static const ShapeBorder pill = StadiumBorder();
}

/// Font weights. Only two: emphasis comes from color and spacing first.
abstract final class AppWeight {
  static const FontWeight regular = FontWeight.w400;
  static const FontWeight medium = FontWeight.w500;
}

/// Text sizes with their line heights. Colors are not set here; take them
/// from [AppColors] (for example `AppText.caption.copyWith(color:
/// context.appColors.textSecondary)`).
abstract final class AppText {
  /// 11: counts and badges only.
  static const TextStyle badge = TextStyle(
    fontSize: 11,
    height: 16 / 11,
    fontWeight: AppWeight.medium,
  );

  /// 13: dates, sources, tags, descriptions and other secondary text.
  static const TextStyle caption = TextStyle(
    fontSize: 13,
    height: 18 / 13,
    fontWeight: AppWeight.regular,
  );

  /// 14: interface text, list rows and buttons.
  static const TextStyle body = TextStyle(
    fontSize: 14,
    height: 20 / 14,
    fontWeight: AppWeight.regular,
  );

  /// 16: Fog and Drop body text (the user's own writing).
  static const TextStyle content = TextStyle(
    fontSize: 16,
    height: 24 / 16,
    fontWeight: AppWeight.regular,
  );

  /// 20: the page title, once per page.
  static const TextStyle title = TextStyle(
    fontSize: 20,
    height: 28 / 20,
    fontWeight: AppWeight.medium,
  );

  /// The bundled monospace face (JetBrains Mono NL, Latin subset; see
  /// assets/fonts/README.md). Japanese in code falls back to the Japanese
  /// face. Use this instead of `'monospace'`, which Web cannot resolve.
  static const String monoFamily = 'Fogdrop Mono';

  /// 14: code blocks, tokens, file names and other text read as code.
  /// Monospace looks larger than proportional text at the same size, so
  /// code sits one step below [content].
  static const TextStyle code = TextStyle(
    fontFamily: monoFamily,
    fontSize: 14,
    height: 22 / 14,
    fontWeight: AppWeight.regular,
  );

  /// Inline `code` inside a paragraph keeps the paragraph's line but is
  /// drawn at this fraction of the surrounding size (14 in 16 body text).
  static const double inlineCodeScale = 14 / 16;

  /// An icon inside a line of text (a task box in a Drop excerpt) is this
  /// many times the text size, so its square is about as tall as Japanese
  /// letters.
  static const double inlineIconScale = 1.1;

  /// Such an icon stands on the baseline and is then moved down by this many
  /// text sizes, so its middle meets the middle of Japanese letters.
  static const double inlineIconDrop = 0.18;
}

/// Heights of the create buttons at the top of the desktop sidebar. The
/// main one ("New Drop") is filled with the primary color; the one under it
/// ("Today's note") is a step weaker: a tonal fill and a little shorter.
abstract final class AppSidebar {
  static const double primaryActionHeight = 48;
  static const double secondaryActionHeight = 40;
}

/// Article link cards under a Fog. The reading card puts the publisher's
/// image across the top at the usual Open Graph shape; the composer keeps a
/// small square thumbnail so the draft stays short.
abstract final class AppLinkCard {
  /// Width / height of the top image (1200 x 630, as most sites publish).
  static const double imageAspectRatio = 1200 / 630;

  /// Side of the square thumbnail in the composer's draft card.
  static const double draftThumbnail = 56;
}

/// Lists in Fog and Drop text (bullets, numbers and `- [ ]` tasks). The
/// Timeline card, the Fog composer and the Drop editor all draw them with
/// these, so a list looks the same while reading and while writing.
abstract final class AppList {
  /// Where the text of a list row starts: the bullet, number or checkbox
  /// sits in a column this wide. Each nesting level moves the row in by the
  /// same width.
  static const double column = 28;

  /// The diameter of a bullet. The dot sits on the middle of the letters of
  /// the first line, the same way as a task checkbox.
  static const double bullet = 6;
}

/// Semantic colors. Built from the active [ColorScheme], so every palette and
/// brightness gets the same roles. Read them with `context.appColors`.
///
/// Fade text by choosing [textSecondary] or [textDisabled], never with
/// `withAlpha` / `withValues(alpha:)`.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.page,
    required this.card,
    required this.text,
    required this.textSecondary,
    required this.textDisabled,
    required this.border,
    required this.divider,
    required this.link,
    required this.tagBackground,
    required this.tagText,
    required this.danger,
    required this.codeBackground,
    required this.sourceBand,
    required this.composingBackground,
    required this.placeholder,
  });

  /// The colors of [theme], built from its [ColorScheme] when the theme was
  /// not made by `buildAppTheme`. For code that has a [ThemeData] but no
  /// [BuildContext] (for example a document stylesheet).
  static AppColors of(ThemeData theme) =>
      theme.extension<AppColors>() ?? AppColors.fromScheme(theme.colorScheme);

  factory AppColors.fromScheme(ColorScheme scheme) => AppColors(
    page: scheme.surface,
    card: scheme.surfaceContainerLow,
    text: scheme.onSurface,
    textSecondary: scheme.onSurfaceVariant,
    textDisabled: scheme.onSurface.withValues(alpha: 0.38),
    border: scheme.outlineVariant,
    divider: scheme.outlineVariant,
    link: scheme.primary,
    tagBackground: scheme.secondaryContainer,
    tagText: scheme.onSecondaryContainer,
    danger: scheme.error,
    codeBackground: scheme.surfaceContainerHighest,
    sourceBand: scheme.outline,
    composingBackground: scheme.secondaryContainer,
    placeholder: scheme.surfaceContainerHighest,
  );

  /// The page background.
  final Color page;

  /// The background of cards and list boxes.
  final Color card;

  /// Main text.
  final Color text;

  /// Dates, sources, descriptions and other secondary text.
  final Color textSecondary;

  /// Unavailable items.
  final Color textDisabled;

  /// Card and field outlines.
  final Color border;

  /// Divider lines.
  final Color divider;

  /// Links and selection. Also the color of primary actions.
  final Color link;

  /// The fill behind tags.
  final Color tagBackground;

  /// Tag text.
  final Color tagText;

  /// Errors only.
  final Color danger;

  /// The fill behind code blocks and inline `code`.
  final Color codeBackground;

  /// The thin band on the leading edge of a Timeline card brought in from
  /// outside (weather, Mastodon), so your own Fogs stand apart.
  final Color sourceBand;

  /// The fill behind text the keyboard is still converting (an IME's
  /// composing region), under its underline.
  final Color composingBackground;

  /// The fill of the gray bars in a loading skeleton, standing in for text
  /// that has not arrived yet.
  final Color placeholder;

  @override
  AppColors copyWith({
    Color? page,
    Color? card,
    Color? text,
    Color? textSecondary,
    Color? textDisabled,
    Color? border,
    Color? divider,
    Color? link,
    Color? tagBackground,
    Color? tagText,
    Color? danger,
    Color? codeBackground,
    Color? sourceBand,
    Color? composingBackground,
    Color? placeholder,
  }) => AppColors(
    page: page ?? this.page,
    card: card ?? this.card,
    text: text ?? this.text,
    textSecondary: textSecondary ?? this.textSecondary,
    textDisabled: textDisabled ?? this.textDisabled,
    border: border ?? this.border,
    divider: divider ?? this.divider,
    link: link ?? this.link,
    tagBackground: tagBackground ?? this.tagBackground,
    tagText: tagText ?? this.tagText,
    danger: danger ?? this.danger,
    codeBackground: codeBackground ?? this.codeBackground,
    sourceBand: sourceBand ?? this.sourceBand,
    composingBackground: composingBackground ?? this.composingBackground,
    placeholder: placeholder ?? this.placeholder,
  );

  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) return this;
    return AppColors(
      page: Color.lerp(page, other.page, t)!,
      card: Color.lerp(card, other.card, t)!,
      text: Color.lerp(text, other.text, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textDisabled: Color.lerp(textDisabled, other.textDisabled, t)!,
      border: Color.lerp(border, other.border, t)!,
      divider: Color.lerp(divider, other.divider, t)!,
      link: Color.lerp(link, other.link, t)!,
      tagBackground: Color.lerp(tagBackground, other.tagBackground, t)!,
      tagText: Color.lerp(tagText, other.tagText, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      codeBackground: Color.lerp(codeBackground, other.codeBackground, t)!,
      sourceBand: Color.lerp(sourceBand, other.sourceBand, t)!,
      composingBackground: Color.lerp(
        composingBackground,
        other.composingBackground,
        t,
      )!,
      placeholder: Color.lerp(placeholder, other.placeholder, t)!,
    );
  }
}

extension AppThemeContext on BuildContext {
  /// The semantic colors of the current theme.
  ///
  /// Falls back to colors built from the current [ColorScheme] when the theme
  /// was not made by `buildAppTheme` (for example in a bare widget test).
  AppColors get appColors => AppColors.of(Theme.of(this));
}
