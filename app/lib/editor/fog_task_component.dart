import 'package:flutter/material.dart';
import 'package:super_editor/super_editor.dart';

import '../theme/design_tokens.dart';

/// The column a task checkbox sits in, before the task text.
const fogCheckboxColumnWidth = 40.0;

/// The shortest a task row gets. The checkbox is 18px, so this leaves a
/// little room above and below it without spreading the list out.
const fogTaskRowMinHeight = 24.0;

/// Where a task row's checkbox goes, measured from the row's text style.
///
/// The row is at least [fogTaskRowMinHeight] tall and the first text line is
/// centered in it. The checkbox is then moved by [checkShift] so it lines up
/// with the middle of the letters, which sit a little below the middle of a
/// tall line box.
class FogTaskLine {
  factory FogTaskLine.of(
    BuildContext context,
    TextStyle style,
    TextDirection direction,
  ) {
    final scaler = MediaQuery.textScalerOf(context);
    final painter = TextPainter(
      text: TextSpan(text: ' ', style: style),
      textDirection: direction,
      textScaler: scaler,
    )..layout();
    final lineHeight = painter.preferredLineHeight;
    final baseline = painter.computeDistanceToActualBaseline(
      TextBaseline.alphabetic,
    );
    painter.dispose();
    final rowHeight = lineHeight
        .clamp(fogTaskRowMinHeight, double.infinity)
        .toDouble();
    final textInset = (rowHeight - lineHeight) / 2;
    // The ink of Japanese text (and Latin lowercase) is centered about a
    // third of an em above the baseline. 0.32em matched the rendered glyphs
    // in both the 1.45 Fog and the 1.35 Drop line heights.
    final fontSize = scaler.scale(style.fontSize ?? 16);
    final letterMiddle = textInset + baseline - fontSize * 0.32;
    return FogTaskLine._(rowHeight, textInset, letterMiddle - rowHeight / 2);
  }

  const FogTaskLine._(this.rowHeight, this.textInset, this.checkShift);

  /// The height of the checkbox column and of the first text line's slot.
  final double rowHeight;

  /// The space above and below the first text line inside [rowHeight].
  final double textInset;

  /// How far down to move the checkbox from the middle of [rowHeight].
  final double checkShift;
}

/// One row of a list: [indent] columns of [AppList.column], the [marker] in
/// one more column as tall as the first line, then the text.
///
/// The Timeline card, the Fog composer and the Drop editor all lay bullets,
/// numbers and `- [ ]` tasks out with this, so they line up the same way.
class FogListRow extends StatelessWidget {
  const FogListRow({
    super.key,
    required this.indent,
    required this.line,
    required this.marker,
    required this.child,
  });

  final int indent;
  final FogTaskLine line;
  final Widget marker;
  final Widget child;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(width: AppList.column * indent),
      SizedBox(width: AppList.column, height: line.rowHeight, child: marker),
      Expanded(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: line.textInset),
          child: child,
        ),
      ),
    ],
  );
}

/// The dot of a bullet row, on the middle of the first line's letters.
class FogBulletMarker extends StatelessWidget {
  const FogBulletMarker({super.key, required this.line, required this.color});

  final FogTaskLine line;
  final Color? color;

  @override
  Widget build(BuildContext context) => Center(
    child: Transform.translate(
      offset: Offset(0, line.checkShift),
      child: Container(
        key: const ValueKey('fog-list-bullet'),
        width: AppList.bullet,
        height: AppList.bullet,
        decoration: BoxDecoration(shape: BoxShape.circle, color: color),
      ),
    ),
  );
}

/// The `1.` of a numbered row, right-aligned in the marker column in the
/// secondary text colour.
class FogOrdinalMarker extends StatelessWidget {
  const FogOrdinalMarker({
    super.key,
    required this.ordinal,
    required this.style,
  });

  final int ordinal;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerRight,
    child: Padding(
      padding: const EdgeInsets.only(right: AppSpace.sm),
      child: Text(
        '$ordinal.',
        style: style.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        softWrap: false,
        overflow: TextOverflow.visible,
      ),
    ),
  );
}

/// The checkbox of a `- [ ]` row, centered on the first line's letters.
class FogTaskCheckbox extends StatelessWidget {
  const FogTaskCheckbox({
    super.key,
    required this.line,
    required this.value,
    required this.onChanged,
  });

  final FogTaskLine line;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => Center(
    child: Transform.translate(
      offset: Offset(0, line.checkShift),
      child: Checkbox(
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
        value: value,
        onChanged: onChanged == null
            ? null
            : (checked) => onChanged!(checked ?? false),
      ),
    ),
  );
}

/// Keeps Super Editor's task model and edit requests. Only the row layout
/// differs: the checkbox sits in the same column as the Timeline card's.
/// Used by the Fog composer and the Drop editor.
class FogTaskComponentBuilder extends TaskComponentBuilder {
  FogTaskComponentBuilder(super.editor);

  @override
  Widget? createComponent(
    SingleColumnDocumentComponentContext componentContext,
    SingleColumnLayoutComponentViewModel componentViewModel,
  ) => componentViewModel is TaskComponentViewModel
      ? FogTaskComponent(
          key: componentContext.componentKey,
          model: componentViewModel,
        )
      : null;
}

/// One `- [ ]` task row, laid out like the Timeline card's ([FogListRow]).
class FogTaskComponent extends StatefulWidget {
  const FogTaskComponent({super.key, required this.model});

  final TaskComponentViewModel model;

  @override
  State<FogTaskComponent> createState() => _FogTaskComponentState();
}

class _FogTaskComponentState extends State<FogTaskComponent>
    with ProxyDocumentComponent<FogTaskComponent>, ProxyTextComposable {
  final _textKey = GlobalKey<TextComponentState>();

  @override
  GlobalKey<State<StatefulWidget>> get childDocumentComponentKey => _textKey;

  @override
  TextComposable get childTextComposable => _textKey.currentState!;

  TextStyle _textStyle(Set<Attribution> attributions) {
    final style = widget.model.textStyleBuilder(attributions);
    if (!widget.model.isComplete) return style;
    return style.copyWith(
      decoration: TextDecoration.combine([
        if (style.decoration case final decoration?) decoration,
        TextDecoration.lineThrough,
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final model = widget.model;
    final line = FogTaskLine.of(context, _textStyle({}), model.textDirection);
    return Directionality(
      textDirection: model.textDirection,
      child: FogListRow(
        indent: model.indent,
        line: line,
        marker: FogTaskCheckbox(
          line: line,
          value: model.isComplete,
          onChanged: model.setComplete,
        ),
        child: TextComponent(
          key: _textKey,
          text: model.text,
          textDirection: model.textDirection,
          textAlign: model.textAlignment,
          textStyleBuilder: _textStyle,
          inlineWidgetBuilders: model.inlineWidgetBuilders,
          textSelection: model.selection,
          selectionColor: model.selectionColor,
          highlightWhenEmpty: model.highlightWhenEmpty,
          underlines: model.createUnderlines(),
        ),
      ),
    );
  }
}

/// Draws bullets and numbered items the way the Timeline card does, in
/// place of super_editor's own list rows (a 4px dot in a wider column). Put
/// it before the default builders. The list's model and edit requests stay
/// super_editor's.
class FogListItemComponentBuilder extends ListItemComponentBuilder {
  const FogListItemComponentBuilder();

  @override
  Widget? createComponent(
    SingleColumnDocumentComponentContext componentContext,
    SingleColumnLayoutComponentViewModel componentViewModel,
  ) => componentViewModel is ListItemComponentViewModel
      ? FogListItemComponent(
          key: componentContext.componentKey,
          model: componentViewModel,
        )
      : null;
}

/// One bullet or numbered row in an editor, laid out with [FogListRow].
class FogListItemComponent extends StatefulWidget {
  const FogListItemComponent({super.key, required this.model});

  final ListItemComponentViewModel model;

  @override
  State<FogListItemComponent> createState() => _FogListItemComponentState();
}

class _FogListItemComponentState extends State<FogListItemComponent>
    with ProxyDocumentComponent<FogListItemComponent>, ProxyTextComposable {
  final _textKey = GlobalKey<TextComponentState>();

  @override
  GlobalKey<State<StatefulWidget>> get childDocumentComponentKey => _textKey;

  @override
  TextComposable get childTextComposable => _textKey.currentState!;

  @override
  Widget build(BuildContext context) {
    final model = widget.model;
    final style = model.textStyleBuilder({});
    final line = FogTaskLine.of(context, style, model.textDirection);
    return Directionality(
      textDirection: model.textDirection,
      child: FogListRow(
        indent: model.indent,
        line: line,
        marker: switch (model) {
          OrderedListItemComponentViewModel(:final ordinalValue) =>
            FogOrdinalMarker(ordinal: ordinalValue ?? 1, style: style),
          _ => FogBulletMarker(line: line, color: style.color),
        },
        child: TextComponent(
          key: _textKey,
          text: model.text,
          textDirection: model.textDirection,
          textAlign: model.textAlignment,
          textStyleBuilder: model.textStyleBuilder,
          inlineWidgetBuilders: model.inlineWidgetBuilders,
          textSelection: model.selection,
          selectionColor: model.selectionColor,
          highlightWhenEmpty: model.highlightWhenEmpty,
          underlines: model.createUnderlines(),
        ),
      ),
    );
  }
}
