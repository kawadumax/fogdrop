import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/material.dart';
import 'package:super_editor/super_editor.dart';
import 'package:url_launcher/url_launcher.dart' as launcher;

import '../theme/design_tokens.dart';
import '../ui/components/managed_todo_badge.dart';
import 'fog_article.dart';
import 'fog_code_block.dart';
import 'fog_markdown_reader.dart';
import 'fog_markdown_style.dart';
import 'fog_references.dart';
import 'fog_rule_component.dart';
import 'fog_task_component.dart';
import 'fog_task_markers.dart';
import 'stored_body.dart';
import 'managed_task_component.dart';
import 'managed_todo.dart';

/// Draws a Fog body in a Timeline or Stream card with plain Flutter text.
///
/// [FogMarkdownReader] builds a whole read-only editor for each card, which
/// made cards slow to appear while scrolling (#165). This reads the same
/// document with the same stylesheet, but draws it with `Text.rich`, so text
/// selection and copy come from the surrounding [SelectionArea].
/// What a Timeline card shows for one stored body: the Markdown it reads
/// ([plain] with any article link, [body] without it) and the article.
typedef FogCardText = ({String plain, String body, FogArticle? article});

/// Recently read stored bodies and card documents, newest last. Decoding a
/// stored document and parsing its Markdown took several milliseconds for
/// each card that scrolled in on a phone, so both are kept and prepared
/// ahead of time (see [prepareFogCardInIdle]).
final _cardTexts = <String, FogCardText>{};
final _cardDocuments = <String, _PreparedCardDocument>{};
const _cardCacheSize = 300;

V _remember<V>(Map<String, V> cache, String key, V Function() make) {
  final cached = cache.remove(key);
  final value = cached ?? make();
  cache[key] = value;
  if (cache.length > _cardCacheSize) cache.remove(cache.keys.first);
  return value;
}

/// The text a Timeline card shows for [stored], decoded once.
FogCardText fogCardTextOf(String stored) => _remember(_cardTexts, stored, () {
  final plain = StoredBody.markdownForReading(stored);
  final parts = StoredBody.editable(stored)
      ? FogArticleMarkdown.split(plain)
      : (body: plain, article: null);
  return (plain: plain, body: parts.body, article: parts.article);
});

class _PreparedCardDocument {
  _PreparedCardDocument(String markdown) {
    final source = fogReaderDocument(markdown);
    managed = ManagedTodos.inDocument(markdown, source);
    annotateFogWebLinks(source);
    document = managed.isEmpty ? source : visualManagedTasks(source, managed);
    references = annotateFogReferences(document);
    taskMarkers = FogTaskMarkers.match(markdown, document);
  }

  // A card only reads these, so cards with the same Markdown can share them.
  late final MutableDocument document;
  late final Map<String, List<FogReference>> references;
  late final FogTaskMarkers taskMarkers;
  late final Map<String, ManagedTodo> managed;
}

_PreparedCardDocument _cardDocumentOf(String markdown) =>
    _remember(_cardDocuments, markdown, () => _PreparedCardDocument(markdown));

final _queuedCards = <String>{};
bool _drainArmed = false;

/// Whether the screen is busy, for example while a list is scrolling. Card
/// bodies are prepared only when it returns false.
bool Function()? fogCardPrepareBusy;

/// Whether [stored] is already decoded and its card document parsed.
@visibleForTesting
bool fogCardPrepared(String stored) {
  final text = _cardTexts[stored];
  if (text == null) return false;
  return StoredBody.emptyIfBlank(text.body).isEmpty ||
      _cardDocuments.containsKey(text.body);
}

/// Decodes [stored] and parses its card document while the app is idle, so
/// the card does not do it in the frame where it first scrolls in.
///
/// The work runs after a frame, a few milliseconds at a time, and waits
/// while anything animates or [fogCardPrepareBusy] says the list is moving.
/// It uses no timer, so nothing is left pending when a screen closes.
void prepareFogCardInIdle(String stored) {
  if (_cardTexts.containsKey(stored) || !_queuedCards.add(stored)) return;
  _armDrain();
}

void _armDrain() {
  if (_drainArmed) return;
  _drainArmed = true;
  final binding = SchedulerBinding.instance;
  binding.addPostFrameCallback((_) => _drain());
  binding.ensureVisualUpdate();
}

void _drain() {
  _drainArmed = false;
  if (_queuedCards.isEmpty) return;
  if (SchedulerBinding.instance.transientCallbackCount > 0 ||
      (fogCardPrepareBusy?.call() ?? false)) {
    // Try again after a later frame; scrolling and animations make frames.
    _drainArmed = true;
    SchedulerBinding.instance.addPostFrameCallback((_) => _drain());
    return;
  }
  final watch = Stopwatch()..start();
  while (_queuedCards.isNotEmpty && watch.elapsedMilliseconds < 4) {
    final stored = _queuedCards.first;
    _queuedCards.remove(stored);
    try {
      final body = fogCardTextOf(stored).body;
      if (StoredBody.emptyIfBlank(body).isNotEmpty) _cardDocumentOf(body);
    } on Object catch (error, stack) {
      // The card parses again when it is built and shows the error there.
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stack),
      );
    }
  }
  if (_queuedCards.isNotEmpty) _armDrain();
}

class FogCardReader extends StatelessWidget {
  const FogCardReader({
    super.key,
    required this.markdown,
    this.onTapTag,
    this.onTapLink,
    this.onTaskToggle,
    this.onTaskUnavailable,
  });

  final String markdown;
  final ValueChanged<String>? onTapTag;
  final ValueChanged<String>? onTapLink;
  final ValueChanged<String>? onTaskToggle;
  final VoidCallback? onTaskUnavailable;

  @override
  Widget build(BuildContext context) {
    final reader = _FogCardDocument(
      key: ValueKey(markdown),
      markdown: markdown,
      onTapTag: onTapTag,
      onTapLink: onTapLink,
      onTaskToggle: onTaskToggle,
      onTaskUnavailable: onTaskUnavailable,
    );
    // Timeline cards already sit in their own SelectionArea (#161).
    return SelectionContainer.maybeOf(context) == null
        ? FogCardSelectionArea(child: reader)
        : reader;
  }
}

/// Text selection inside one card. A tap outside every card and selection
/// toolbar ends the selection, as it did when each card was a reader.
class FogCardSelectionArea extends StatefulWidget {
  const FogCardSelectionArea({super.key, required this.child});

  final Widget child;

  @override
  State<FogCardSelectionArea> createState() => _FogCardSelectionAreaState();
}

class _FogCardSelectionAreaState extends State<FogCardSelectionArea> {
  final _area = GlobalKey<SelectionAreaState>();
  final _focus = FocusNode(debugLabel: 'FogCardSelectionArea');
  var _downOutside = false;

  void _endSelection() {
    if (!_focus.hasFocus) return;
    final region = _area.currentState?.selectableRegion;
    region?.hideToolbar();
    region?.clearSelection();
    _focus.unfocus();
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TapRegion(
    // A tap that starts and ends outside the card ends the selection. It
    // ends on lifting the finger, so a tap on the selection toolbar (which
    // sits outside the card) copies first. A long press that drifts past
    // the card's edge started inside, so it keeps its selection.
    onTapInside: (_) => _downOutside = false,
    onTapOutside: (_) => _downOutside = true,
    onTapUpOutside: (_) {
      if (_downOutside) _endSelection();
    },
    child: SelectionArea(key: _area, focusNode: _focus, child: widget.child),
  );
}

class _FogCardDocument extends StatefulWidget {
  const _FogCardDocument({
    super.key,
    required this.markdown,
    this.onTapTag,
    this.onTapLink,
    this.onTaskToggle,
    this.onTaskUnavailable,
  });

  final String markdown;
  final ValueChanged<String>? onTapTag;
  final ValueChanged<String>? onTapLink;
  final ValueChanged<String>? onTaskToggle;
  final VoidCallback? onTaskUnavailable;

  @override
  State<_FogCardDocument> createState() => _FogCardDocumentState();
}

class _FogCardDocumentState extends State<_FogCardDocument> {
  late final MutableDocument _document;
  late final Map<String, List<FogReference>> _references;
  late final FogTaskMarkers _taskMarkers;
  final _managed = <String, ManagedTodo>{};
  final _recognizers = <Object, TapGestureRecognizer>{};

  ThemeData? _theme;
  Locale? _locale;
  late Stylesheet _stylesheet;

  @override
  void initState() {
    super.initState();
    final prepared = _cardDocumentOf(widget.markdown);
    _managed.addAll(prepared.managed);
    _document = prepared.document;
    _references = prepared.references;
    _taskMarkers = prepared.taskMarkers;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final theme = Theme.of(context);
    final locale = Localizations.maybeLocaleOf(context);
    if (theme == _theme && locale == _locale) return;
    _theme = theme;
    _locale = locale;
    _stylesheet = fogMarkdownStyles(theme, reading: true, locale: locale);
  }

  @override
  void dispose() {
    for (final recognizer in _recognizers.values) {
      recognizer.dispose();
    }
    super.dispose();
  }

  bool get _canToggle => widget.onTaskToggle != null;

  /// The styles super_editor would give [node], merged the same way.
  Map<String, dynamic> _styles(DocumentNode node) {
    final styles = <String, dynamic>{};
    for (final rule in _stylesheet.rules) {
      if (!rule.selector.matches(_document, node)) continue;
      for (final MapEntry(:key, :value)
          in rule.styler(_document, node).entries) {
        final old = styles[key];
        if (old == null) {
          styles[key] = value;
        } else if (old is TextStyle && value is TextStyle) {
          styles[key] = old.merge(value);
        } else if (old is CascadingPadding && value is CascadingPadding) {
          styles[key] = value.applyOnTopOf(old);
        }
      }
    }
    return styles;
  }

  TapGestureRecognizer? _tapFor(String nodeId, int offset, Set<Attribution> a) {
    for (final ref in _references[nodeId] ?? const <FogReference>[]) {
      if (offset < ref.start || offset >= ref.end) continue;
      final callback = switch (ref.kind) {
        FogReferenceKind.tag => widget.onTapTag,
        FogReferenceKind.dropLink => widget.onTapLink,
      };
      if (callback == null) return null;
      return _recognizers.putIfAbsent((
        nodeId,
        ref.start,
      ), () => TapGestureRecognizer()..onTap = () => callback(ref.value));
    }
    final link = a.whereType<LinkAttribution>().firstOrNull;
    final url = link == null
        ? null
        : FogArticle.fromUrl(link.plainTextUri)?.url;
    if (url == null) return null;
    return _recognizers.putIfAbsent((
      nodeId,
      url,
    ), () => TapGestureRecognizer()..onTap = () => unawaited(_open(url)));
  }

  Future<void> _open(Uri url) async {
    try {
      await launcher.launchUrl(url, webOnlyWindowName: '_blank');
    } on Exception {
      // An unavailable platform handler must not break the card.
    }
  }

  /// The text of one node, split wherever its look or its tap target
  /// changes. Each tag, Drop link and web link gets its own recognizer.
  Widget _text(TextNode node, TextStyle Function(Set<Attribution>) style) {
    final text = node.text;
    final plain = text.toPlainText();
    if (plain.isEmpty) return Text('', style: style({}));
    final breaks = <int>{0, plain.length};
    for (final span in text.spans.collapseSpans(contentLength: plain.length)) {
      breaks
        ..add(span.start)
        ..add(span.end + 1);
    }
    for (final ref in _references[node.id] ?? const <FogReference>[]) {
      breaks
        ..add(ref.start)
        ..add(ref.end);
    }
    final points = breaks.where((b) => b >= 0 && b <= plain.length).toList()
      ..sort();
    final children = <InlineSpan>[];
    for (var i = 0; i + 1 < points.length; i++) {
      final start = points[i];
      final end = points[i + 1];
      if (start == end) continue;
      final attributions = text.getAllAttributionsAt(start);
      children.add(
        TextSpan(
          text: plain.substring(start, end),
          style: style(attributions),
          recognizer: _tapFor(node.id, start, attributions),
        ),
      );
    }
    // The paragraph is only as wide as its text, so a long press beside a
    // short line lands on nothing rather than on the end of the line.
    return Align(
      alignment: AlignmentDirectional.topStart,
      child: Text.rich(TextSpan(children: children)),
    );
  }

  /// The ordinal of an ordered item among the ordered items right above it
  /// at the same depth, counted from 1.
  int _ordinal(ListItemNode node) {
    var ordinal = 1;
    var index = _document.getNodeIndexById(node.id) - 1;
    while (index >= 0) {
      final above = _document.getNodeAt(index);
      if (above is! ListItemNode || above.indent < node.indent) break;
      if (above.indent == node.indent) {
        if (above.type != ListItemType.ordered) break;
        ordinal++;
      }
      index--;
    }
    return ordinal;
  }

  Widget _node(DocumentNode node) {
    final styles = _styles(node);
    final block = styles[Styles.textStyle] as TextStyle? ?? const TextStyle();
    TextStyle inline(Set<Attribution> a) =>
        _stylesheet.inlineTextStyler(a, block);
    final padding = switch (styles[Styles.padding]) {
      final CascadingPadding p => EdgeInsets.only(
        top: p.top ?? 0,
        bottom: p.bottom ?? 0,
      ),
      _ => EdgeInsets.zero,
    };
    final Widget child;
    if (managedNodeStatus(node) case final status? when node is TextNode) {
      child = _ManagedRow(
        status: status,
        style: inline({}),
        text: (style) => _text(node, style),
        textStyle: inline,
        onChange: _canToggle
            ? (next) {
                final todo = _managed[node.id];
                if (todo == null || next == todo.status) return;
                widget.onTaskToggle?.call(todo.changeIn(widget.markdown, next));
              }
            : null,
      );
    } else if (node is TaskNode) {
      TextStyle done(Set<Attribution> a) {
        final style = inline(a);
        if (!node.isComplete) return style;
        return style.copyWith(
          decoration: TextDecoration.combine([
            ?style.decoration,
            TextDecoration.lineThrough,
          ]),
        );
      }

      final line = FogTaskLine.of(context, inline({}), TextDirection.ltr);
      child = FogListRow(
        indent: node.indent,
        line: line,
        marker: FogTaskCheckbox(
          line: line,
          value: node.isComplete,
          onChanged: !_canToggle
              ? null
              : (checked) {
                  final updated = _taskMarkers.canToggle(node.id)
                      ? _taskMarkers.toggle(node.id, checked)
                      : null;
                  if (updated == null) {
                    widget.onTaskUnavailable?.call();
                    return;
                  }
                  widget.onTaskToggle?.call(updated);
                },
        ),
        child: _text(node, done),
      );
    } else if (node is ListItemNode) {
      final style = inline({});
      final line = FogTaskLine.of(context, style, TextDirection.ltr);
      child = FogListRow(
        indent: node.indent,
        line: line,
        marker: node.type == ListItemType.ordered
            ? FogOrdinalMarker(ordinal: _ordinal(node), style: style)
            : FogBulletMarker(line: line, color: style.color),
        child: _text(node, inline),
      );
    } else if (node is TextNode &&
        FogCodeBlockComponentBuilder.isCodeBlock(node)) {
      child = DecoratedBox(
        key: const ValueKey('fog-code-block'),
        decoration: BoxDecoration(
          color: context.appColors.codeBackground,
          borderRadius: AppRadius.controlAll,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.md,
            vertical: AppSpace.sm,
          ),
          child: SizedBox(width: double.infinity, child: _text(node, inline)),
        ),
      );
    } else if (node is TextNode &&
        node.getMetadataValue(NodeMetadata.blockType) ==
            blockquoteAttribution) {
      child = DecoratedBox(
        decoration: BoxDecoration(
          color: styles[Styles.backgroundColor] as Color?,
          borderRadius: styles[Styles.borderRadius] as BorderRadius?,
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.lg),
          child: SizedBox(width: double.infinity, child: _text(node, inline)),
        ),
      );
    } else if (node is TextNode) {
      child = _text(node, inline);
    } else if (node is HorizontalRuleNode) {
      child = Divider(height: fogRuleHeight, color: context.appColors.divider);
    } else {
      child = const SizedBox.shrink();
    }
    return Padding(padding: padding, child: child);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [for (final node in _document) _node(node)],
  );
}

/// A `TODO` / `DOING` / `DONE` row with its checkbox and status badge, as
/// the editors draw it on a card.
class _ManagedRow extends StatelessWidget {
  const _ManagedRow({
    required this.status,
    required this.style,
    required this.text,
    required this.textStyle,
    required this.onChange,
  });

  final ManagedTodoStatus status;
  final TextStyle style;
  final Widget Function(TextStyle Function(Set<Attribution>)) text;
  final TextStyle Function(Set<Attribution>) textStyle;
  final ValueChanged<ManagedTodoStatus>? onChange;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final closed = !status.isOpen;
    TextStyle title(Set<Attribution> a) {
      final base = textStyle(a);
      return closed ? base.copyWith(color: colors.onSurfaceVariant) : base;
    }

    final line = FogTaskLine.of(context, title({}), TextDirection.ltr);
    final lift = line.checkShift.clamp(-AppSpace.xs, AppSpace.xs).toDouble();
    final ja = Localizations.localeOf(context).languageCode == 'ja';
    return Padding(
      padding: managedTaskRowGap,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.surfaceContainerHigh,
          borderRadius: managedTaskRowRadius,
        ),
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            0,
            AppSpace.xs - lift,
            AppSpace.sm,
            AppSpace.xs + lift,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: fogCheckboxColumnWidth,
                height: line.rowHeight,
                child: Transform.translate(
                  offset: Offset(0, line.checkShift),
                  child: Checkbox(
                    value: status == ManagedTodoStatus.done,
                    semanticLabel: ja ? 'タスクを完了' : 'Complete task',
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    onChanged:
                        onChange == null ||
                            status == ManagedTodoStatus.cancelled
                        ? null
                        : (value) => onChange!(
                            value == true
                                ? ManagedTodoStatus.done
                                : ManagedTodoStatus.todo,
                          ),
                  ),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: EdgeInsetsDirectional.fromSTEB(
                    0,
                    line.textInset,
                    AppSpace.sm,
                    line.textInset,
                  ),
                  child: text(title),
                ),
              ),
              SizedBox(
                height: line.rowHeight,
                child: Center(
                  child: Transform.translate(
                    offset: Offset(0, line.checkShift),
                    child: ManagedTodoBadge(
                      status,
                      onChange: onChange,
                      showMenuIndicator: onChange != null,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
