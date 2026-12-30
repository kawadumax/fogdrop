import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:super_editor/super_editor.dart';

import '../theme/app_typography.dart';
import '../theme/design_tokens.dart';
import 'fog_article.dart';
import 'fog_live_references.dart';
import 'managed_todo.dart';
export '../theme/app_typography.dart'
    show appDocumentLocaleStyle, appJapaneseFontFamily;

const fogReferenceAttribution = NamedAttribution('fogdrop-internal-reference');

/// Writer and timeline use the same parser and compact paragraph typography.
MutableDocument parseFogMarkdown(String source) =>
    deserializeMarkdownToDocument(
      source,
      syntax: MarkdownSyntax.normal,
      encodeHtml: true,
    );

Stylesheet fogMarkdownStyles(
  ThemeData theme, {
  required bool reading,
  Locale? locale,
}) {
  final colors = theme.colorScheme;
  final body = theme.textTheme.bodyLarge ?? const TextStyle(fontSize: 16);
  return defaultStylesheet.copyWith(
    documentPadding: reading ? EdgeInsets.zero : const EdgeInsets.all(8),
    // The upstream stylesheet keeps the first scalar width it sees.
    addRulesBefore: [
      StyleRule(
        BlockSelector.all,
        (_, _) => {Styles.maxWidth: double.infinity},
      ),
    ],
    addRulesAfter: [
      StyleRule(BlockSelector.all, (_, node) {
        final block = node.getMetadataValue('blockType');
        final headingSize = switch (block) {
          header1Attribution => 23.0,
          header2Attribution => 21.0,
          header3Attribution => 19.0,
          header4Attribution ||
          header5Attribution ||
          header6Attribution => 17.0,
          _ => null,
        };
        final code = block == codeAttribution;
        final textStyle = code
            ? AppText.code.copyWith(fontFamilyFallback: body.fontFamilyFallback)
            : TextStyle(
                fontFamily: body.fontFamily,
                fontFamilyFallback: body.fontFamilyFallback,
                fontSize: headingSize ?? body.fontSize ?? 16,
                height: 1.45,
              );
        return {
          Styles.padding: CascadingPadding.only(
            left: reading ? 0 : 4,
            right: reading ? 0 : 4,
            top: code
                ? AppSpace.xs
                : headingSize != null
                ? 6
                : 0,
            bottom: code ? AppSpace.xs : 0,
          ),
          Styles.textStyle: textStyle,
        };
      }),
      fogBlockquoteStyleRule(theme),
      StyleRule(
        BlockSelector.all.first(),
        (_, _) => {Styles.padding: const CascadingPadding.only(top: 0)},
      ),
    ],
    // A timeline entry is a passive document. No custom inline widgets that
    // can fetch content, alter the document, or interpret user HTML.
    inlineWidgetBuilders: reading ? [] : null,
    inlineTextStyler: (attributions, existing) {
      final text = fogInlineCodeStyle(
        theme,
        attributions,
        appDocumentLocaleStyle(
          defaultStylesheet.inlineTextStyler(attributions, existing),
          locale,
        ),
      );
      if (attributions.contains(fogReferenceAttribution) ||
          attributions.contains(fogLiveReferenceAttribution)) {
        return text.copyWith(
          color: colors.primary,
          decoration: TextDecoration.underline,
        );
      }
      return fogLinkStyle(theme, attributions, text) ??
          text.copyWith(color: colors.onSurface);
    },
  );
}

/// The look of text still being converted by the IME: a quiet accent fill
/// behind it and a line under it in the text colour. super_editor draws only
/// a black line by default, which disappears on a dark background.
///
/// [lineExtent] is the height of one line of the block (font size × line
/// height, after text scaling). Without it only the line is drawn.
UnderlineStyle fogComposingStyle(ThemeData theme, {double? lineExtent}) =>
    FogComposingStyle(
      line: theme.colorScheme.onSurface,
      fill: AppColors.of(theme).composingBackground,
      lineExtent: lineExtent,
    );

/// The composing look for a block whose line height isn't known here.
StyleRule fogComposingStyleRule(ThemeData theme) => StyleRule(
  BlockSelector.all,
  (_, _) => {Styles.composingRegionUnderlineStyle: fogComposingStyle(theme)},
);

/// Puts [fogComposingStyle] on the block being composed.
///
/// A stylesheet entry is not enough: super_editor's composing-region phase
/// copies each text view model, and its copy drops
/// `composingRegionUnderlineStyle`, so the stylesheet's choice never reaches
/// Android or iOS. This phase runs after that one (and after selection).
class FogComposingPlugin extends SuperEditorPlugin {
  FogComposingPlugin({
    required ThemeData theme,
    TextScaler textScaler = TextScaler.noScaling,
  }) : _phase = FogComposingPhase(theme: theme, textScaler: textScaler);

  final FogComposingPhase _phase;

  void update(ThemeData theme, TextScaler textScaler) =>
      _phase.update(theme, textScaler);

  @override
  List<SingleColumnLayoutStylePhase> get appendedStylePhases => [_phase];
}

class FogComposingPhase extends SingleColumnLayoutStylePhase {
  FogComposingPhase({required ThemeData theme, required TextScaler textScaler})
    : _theme = theme,
      _textScaler = textScaler;

  ThemeData _theme;
  TextScaler _textScaler;

  void update(ThemeData theme, TextScaler textScaler) {
    if (theme == _theme && textScaler == _textScaler) return;
    _theme = theme;
    _textScaler = textScaler;
    markDirty();
  }

  @override
  SingleColumnLayoutViewModel style(
    Document document,
    SingleColumnLayoutViewModel viewModel,
  ) {
    if (!viewModel.componentViewModels.any(_composing)) return viewModel;
    return SingleColumnLayoutViewModel(
      padding: viewModel.padding,
      componentViewModels: [
        for (final model in viewModel.componentViewModels)
          if (_composing(model))
            (model.copy() as TextComponentViewModel)
              ..composingRegionUnderlineStyle = fogComposingStyle(
                _theme,
                lineExtent: fogLineExtent(
                  (model as TextComponentViewModel).textStyleBuilder(const {}),
                  _textScaler,
                ),
              )
          else
            model,
      ],
    );
  }

  static bool _composing(SingleColumnLayoutComponentViewModel model) =>
      model is TextComponentViewModel && model.composingRegion != null;
}

/// Line height of [style] once [scaler] has scaled its font size.
double fogLineExtent(TextStyle style, TextScaler scaler) =>
    scaler.scale(style.fontSize ?? 16) * (style.height ?? 1.2);

class FogComposingStyle implements UnderlineStyle {
  const FogComposingStyle({
    required this.line,
    required this.fill,
    this.lineExtent,
    this.thickness = 2,
  });

  final Color line;
  final Color fill;
  final double? lineExtent;
  final double thickness;

  /// super_text_layout places each segment this far below the text box.
  static const _gap = 1.0;

  @override
  double get offset => 0;

  @override
  // The parameter type comes from [UnderlineStyle]; super_editor doesn't
  // export it, and super_text_layout isn't a direct dependency.
  CustomPainter createPainter(underlines) => _FogComposingPainter([
    for (final segment in underlines) ...[segment.start, segment.end],
  ], this);
}

class _FogComposingPainter extends CustomPainter {
  _FogComposingPainter(this.ends, this.style);

  /// Start and end of each segment, in pairs.
  final List<Offset> ends;
  final FogComposingStyle style;

  @override
  void paint(Canvas canvas, Size size) {
    final extent = style.lineExtent;
    if (extent != null) {
      final fill = Paint()..color = style.fill;
      for (var i = 0; i + 1 < ends.length; i += 2) {
        final bottom = ends[i].dy - FogComposingStyle._gap;
        canvas.drawRect(
          Rect.fromLTRB(ends[i].dx, bottom - extent, ends[i + 1].dx, bottom),
          fill,
        );
      }
    }
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..color = style.line
      ..strokeWidth = style.thickness;
    for (var i = 0; i + 1 < ends.length; i += 2) {
      canvas.drawLine(ends[i], ends[i + 1], pen);
    }
  }

  @override
  bool shouldRepaint(_FogComposingPainter old) =>
      old.style.line != style.line ||
      old.style.fill != style.fill ||
      old.style.lineExtent != style.lineExtent ||
      !listEquals(old.ends, ends);
}

/// A quote (`> `) reads as a quiet panel in the text's own weight.
/// super_editor's default draws it as large bold grey text with no marker.
StyleRule fogBlockquoteStyleRule(ThemeData theme) => StyleRule(
  BlockSelector(blockquoteAttribution.id),
  (_, _) => {
    Styles.backgroundColor: theme.colorScheme.surfaceContainerHighest,
    Styles.borderRadius: AppRadius.controlAll,
    Styles.textStyle: const TextStyle(fontWeight: AppWeight.regular),
  },
);

/// Gives fenced code blocks (```) the bundled monospace face, for a
/// stylesheet that otherwise keeps super_editor's defaults.
final fogCodeBlockStyleRule = StyleRule(
  BlockSelector(codeAttribution.id),
  (_, _) => {Styles.textStyle: AppText.code},
);

/// Inline `code` in a paragraph: the bundled monospace face, one step
/// smaller than the text around it, on the code fill.
///
/// super_editor also passes a code block's own block type here, so text that
/// already has the code face (from the block rule) is left alone: the block
/// keeps its size and gets no fill of its own, because its box has one.
TextStyle fogInlineCodeStyle(
  ThemeData theme,
  Set<Attribution> attributions,
  TextStyle text,
) {
  if (!attributions.contains(codeAttribution) ||
      text.fontFamily == AppText.monoFamily) {
    return text;
  }
  return text.copyWith(
    fontFamily: AppText.monoFamily,
    fontSize:
        (text.fontSize ?? AppText.content.fontSize!) * AppText.inlineCodeScale,
    backgroundColor: AppColors.of(theme).codeBackground,
  );
}

/// A bullet, a `- [ ]` task or a TODO row: one line of a list.
bool _isListRow(DocumentNode? node) =>
    node is ListItemNode || node is TaskNode || managedNodeStatus(node) != null;

const dropBodyLineHeight = 1.35;
const dropMobileBodyFontSize = 18.0;
const dropMobileBreakpoint = 600.0;
const dropBodyContentPadding = EdgeInsets.fromLTRB(12, 10, 12, 12);

/// Drop bodies use the whole editor pane and a tighter reading rhythm. Leave
/// the Fog capture and timeline styles independent.
Stylesheet dropMarkdownStyles(
  ThemeData theme,
  Locale? locale, {
  bool mobile = false,
}) {
  final body = theme.textTheme.bodyLarge ?? const TextStyle(fontSize: 16);
  return defaultStylesheet.copyWith(
    documentPadding: dropBodyContentPadding,
    addRulesBefore: [
      StyleRule(
        BlockSelector.all,
        (_, _) => {Styles.maxWidth: double.infinity},
      ),
    ],
    addRulesAfter: [
      StyleRule(BlockSelector.all, (document, node) {
        final type = node.getMetadataValue('blockType');
        final headingSize = switch (type) {
          header1Attribution => 26.0,
          header2Attribution => 23.0,
          header3Attribution => 20.0,
          header4Attribution ||
          header5Attribution ||
          header6Attribution => 18.0,
          _ => null,
        };
        final blank = node is ParagraphNode && node.text.toPlainText().isEmpty;
        final code = type == codeAttribution;
        // Items of one list sit closer together than separate paragraphs.
        final listContinues =
            _isListRow(node) && _isListRow(document.getNodeBeforeById(node.id));
        // The same faces as Fog text, so Japanese is drawn the same way.
        final textStyle = code
            ? AppText.code.copyWith(fontFamilyFallback: body.fontFamilyFallback)
            : TextStyle(
                fontFamily: body.fontFamily,
                fontFamilyFallback: body.fontFamilyFallback,
                fontSize: headingSize != null
                    ? headingSize + (mobile ? 1 : 0)
                    : mobile
                    ? dropMobileBodyFontSize
                    : body.fontSize ?? 16,
                height: dropBodyLineHeight,
              );
        return {
          Styles.padding: CascadingPadding.only(
            left: 0,
            right: 0,
            top: blank
                ? 0
                : headingSize != null
                ? 12
                : listContinues
                ? 1
                : 4,
            bottom: code ? AppSpace.xs : 0,
          ),
          Styles.textStyle: textStyle,
        };
      }),
      fogBlockquoteStyleRule(theme),
      StyleRule(
        BlockSelector.all.first(),
        (_, _) => {Styles.padding: const CascadingPadding.only(top: 0)},
      ),
    ],
    inlineTextStyler: (attributions, existing) {
      final text = fogInlineCodeStyle(
        theme,
        attributions,
        appDocumentLocaleStyle(
          defaultStylesheet.inlineTextStyler(attributions, existing),
          locale,
        ),
      );
      return fogEditingTextColor(theme, attributions, text);
    },
  );
}

/// Colour while writing, as the Timeline card shows it: `#tag` and
/// `[[Drop]]` in the accent colour and underlined, links as [fogLinkStyle],
/// everything else in the text colour.
TextStyle fogEditingTextColor(
  ThemeData theme,
  Set<Attribution> attributions,
  TextStyle text,
) {
  if (attributions.contains(fogLiveReferenceAttribution)) {
    return text.copyWith(
      color: theme.colorScheme.primary,
      decoration: TextDecoration.underline,
    );
  }
  return fogLinkStyle(theme, attributions, text) ??
      text.copyWith(color: theme.colorScheme.onSurface);
}

/// A web link as the Timeline card shows it: an http(s) address in the
/// accent colour, underlined; any other link as plain text. Null when
/// [attributions] hold no link. The editors use the same, so a link looks
/// the same while writing.
TextStyle? fogLinkStyle(
  ThemeData theme,
  Set<Attribution> attributions,
  TextStyle text,
) {
  final link = attributions.whereType<LinkAttribution>().firstOrNull;
  if (link == null) return null;
  final colors = theme.colorScheme;
  final allowed = FogArticle.fromUrl(link.plainTextUri) != null;
  return text.copyWith(
    color: allowed ? colors.primary : colors.onSurface,
    decoration: allowed ? TextDecoration.underline : TextDecoration.none,
  );
}
