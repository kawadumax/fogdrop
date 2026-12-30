import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:super_editor/super_editor.dart';
import 'package:url_launcher/url_launcher.dart' as launcher;

import 'fog_article.dart';
import 'fog_code_block.dart';
import 'fog_rule_component.dart';
import 'fog_document.dart';
import 'fog_markdown_style.dart';
import 'fog_references.dart';
import 'fog_task_component.dart';
import 'fog_task_markers.dart';
import 'managed_task_component.dart';
import 'managed_todo.dart';

/// Renders Fog Markdown in a Timeline or Stream card without writing the body.
/// Interactive task controls are installed only when the caller can write the Fog.
class FogMarkdownReader extends StatelessWidget {
  const FogMarkdownReader({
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
  Widget build(BuildContext context) => _FogMarkdownDocument(
    key: ValueKey((markdown, onTaskToggle != null)),
    markdown: markdown,
    onTapTag: onTapTag,
    onTapLink: onTapLink,
    onTaskToggle: onTaskToggle,
    onTaskUnavailable: onTaskUnavailable,
  );
}

class _FogMarkdownDocument extends StatefulWidget {
  const _FogMarkdownDocument({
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
  State<_FogMarkdownDocument> createState() => _FogMarkdownDocumentState();
}

class _FogMarkdownDocumentState extends State<_FogMarkdownDocument> {
  final _composer = MutableDocumentComposer();
  final _selectionTapRegionId = Editor.createNodeId();
  final _selectionControls = MagnifierAndToolbarController();
  final _selectionOverlay = OverlayPortalController()..show();
  late final _document = _readDocument(widget.markdown);
  final _managed = <String, ManagedTodo>{};

  MutableDocument _readDocument(String markdown) {
    final source = fogReaderDocument(markdown);
    final managed = ManagedTodos.inDocument(markdown, source);
    annotateFogWebLinks(source);
    if (managed.isEmpty) return source;
    _managed.addAll(managed);
    // The same row as the editors: checkbox, text and status badge.
    return visualManagedTasks(source, managed);
  }

  late final _managedTasks = ManagedTaskComponentBuilder(
    _document,
    () => widget.onTaskToggle != null,
    (nodeId, next) {
      final todo = _managed[nodeId];
      if (todo == null || next == todo.status) return;
      widget.onTaskToggle?.call(todo.changeIn(widget.markdown, next));
    },
    readOnly: true,
  );
  late final _references = annotateFogReferences(_document);
  late final _taskMarkers = FogTaskMarkers.match(widget.markdown, _document);
  late final _taskBuilder = _TimelineTaskBuilder(
    _taskMarkers,
    canToggle: widget.onTaskToggle != null,
    (nodeId, checked) {
      final updated = _taskMarkers.toggle(nodeId, checked);
      if (updated == null) {
        widget.onTaskUnavailable?.call();
        return;
      }
      widget.onTaskToggle?.call(updated);
    },
  );
  late final _editor = createDefaultDocumentEditor(
    document: _document,
    composer: _composer,
    isHistoryEnabled: false,
  );
  late final SuperReaderContentTapDelegateFactory _tapDelegate = (_) =>
      _FogReferenceTapHandler(
        _document,
        _references,
        (reference) {
          final callback = switch (reference.kind) {
            FogReferenceKind.tag => widget.onTapTag,
            FogReferenceKind.dropLink => widget.onTapLink,
          };
          callback?.call(reference.value);
          return callback != null;
        },
        _managedTap,
        _dismissSelection,
      );

  // The task row's checkbox and badge take their own taps in a card.
  bool _managedTap(DocumentTapDetails details) => false;

  ThemeData? _theme;
  Locale? _locale;
  late Stylesheet _stylesheet;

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

  void _dismissSelection() {
    _selectionControls.hideToolbar();
    if (_composer.selection == null) return;
    _editor.execute([
      const ChangeSelectionRequest(
        null,
        SelectionChangeType.clearSelection,
        SelectionReason.userInteraction,
      ),
    ]);
  }

  Widget _buildAndroidSelectionToolbar(BuildContext context) {
    return ListenableBuilder(
      listenable: _selectionControls,
      builder: (context, _) {
        final above = _selectionControls.toolbarTopAnchor;
        final below = _selectionControls.toolbarBottomAnchor;
        if (!_selectionControls.shouldDisplayToolbar ||
            above == null ||
            below == null) {
          return const SizedBox.shrink();
        }
        final labels = MaterialLocalizations.of(context);
        return TextSelectionToolbar(
          anchorAbove: above,
          anchorBelow: below,
          children: [
            TapRegion(
              groupId: _selectionTapRegionId,
              child: TextSelectionToolbarTextButton(
                padding: TextSelectionToolbarTextButton.getPadding(0, 2),
                onPressed: () {
                  final selection = _composer.selection;
                  if (selection == null || selection.isCollapsed) return;
                  copy(document: _document, selection: selection);
                  _selectionControls.hideToolbar();
                },
                child: Text(labels.copyButtonLabel),
              ),
            ),
            TapRegion(
              groupId: _selectionTapRegionId,
              child: TextSelectionToolbarTextButton(
                padding: TextSelectionToolbarTextButton.getPadding(1, 2),
                onPressed: () => selectAll(_editor),
                child: Text(labels.selectAllButtonLabel),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildReader(BuildContext context) {
    final reader = SuperReader(
      editor: _editor,
      stylesheet: _stylesheet,
      shrinkWrap: true,
      overlayController: _selectionControls,
      contentTapDelegateFactory: _tapDelegate,
      componentBuilders: [
        _managedTasks,
        _taskBuilder,
        const FogCodeBlockComponentBuilder(),
        const FogListItemComponentBuilder(),
        const FogHorizontalRuleComponentBuilder(),
        for (final builder in readOnlyDefaultComponentBuilders)
          if (builder is! ImageComponentBuilder) builder,
      ],
    );
    if (defaultTargetPlatform != TargetPlatform.android) return reader;
    // SuperReader deliberately suppresses its Android overlay toolbar on Web.
    // Reuse its selection and anchor calculations without modifying gestures.
    return TapRegion(
      groupId: _selectionTapRegionId,
      onTapOutside: (_) => _dismissSelection(),
      child: OverlayPortal.targetsRootOverlay(
        controller: _selectionOverlay,
        overlayChildBuilder: _buildAndroidSelectionToolbar,
        child: reader,
      ),
    );
  }

  @override
  void dispose() {
    _editor.dispose();
    _composer.dispose();
    _selectionControls.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(
        scrollbars: false,
        physics: const NeverScrollableScrollPhysics(),
      ),
      // SuperReader adopts its nearest *vertical* Scrollable when present
      // and emits a sliver. Each timeline item is a box, not that sliver's
      // viewport. A locked horizontal boundary keeps the reader sized to
      // its document, while all user scrolling stays on the timeline.
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        primary: false,
        physics: const NeverScrollableScrollPhysics(),
        child: SizedBox(
          width: constraints.maxWidth,
          child: _buildReader(context),
        ),
      ),
    ),
  );
}

/// Draws `- [ ]` tasks with the same row as the editors. The checkbox only
/// works when the card lets tasks be ticked and the marker can be found.
class _TimelineTaskBuilder extends ReadOnlyTaskComponentBuilder {
  const _TimelineTaskBuilder(
    this.markers,
    this.onToggle, {
    required this.canToggle,
  });

  final FogTaskMarkers markers;
  final void Function(String, bool) onToggle;
  final bool canToggle;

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

  @override
  TaskComponentViewModel? createViewModel(
    Document document,
    DocumentNode node,
  ) {
    final model = super.createViewModel(document, node);
    if (model != null && canToggle && markers.canToggle(node.id)) {
      model.setComplete = (checked) => onToggle(node.id, checked);
    }
    return model;
  }
}

/// Parses a card body for reading. Images become their alt text, and an
/// unusually long or malformed body stays one plain paragraph.
MutableDocument fogReaderDocument(String markdown) {
  if (markdown.length <= 40000) {
    try {
      // Show `&` and `<` as written, not as `&amp;` / `&lt;`.
      final parsed = FogDocuments.decodedMarkdown(
        parseFogMarkdown(managedMarkdownForParsing(markdown)),
      );
      return MutableDocument(
        nodes: [
          for (final node in parsed)
            if (node is ImageNode)
              // Never create a network-backed image from a posted URL.
              ParagraphNode(
                id: node.id,
                text: AttributedText(
                  node.altText.isEmpty ? '![…]' : node.altText,
                ),
                metadata: {'blockType': codeAttribution},
              )
            else if (FogCodeBlockComponentBuilder.isCodeBlock(node) &&
                (node as ParagraphNode).text.toPlainText().endsWith('\n'))
              // The Markdown parser keeps the newline before the closing
              // fence, which would show as an empty last line in the box.
              node.copyParagraphWith(
                text: node.text.copyText(0, node.text.length - 1),
              )
            else
              node,
        ],
      );
    } on Object {
      // Malformed or unusually long bodies remain readable without parsing.
    }
  }
  return MutableDocument(
    nodes: [
      ParagraphNode(id: Editor.createNodeId(), text: AttributedText(markdown)),
    ],
  );
}

/// Marks tags and Drop links so they draw as links, and returns them by node.
Map<String, List<FogReference>> annotateFogReferences(
  MutableDocument document,
) {
  final result = <String, List<FogReference>>{};
  for (final node in document) {
    if (node is! TextNode) continue;
    final references = FogReferences.inNode(node).toList();
    if (references.isEmpty) continue;
    result[node.id] = references;
    for (final reference in references) {
      node.text.addAttribution(
        fogReferenceAttribution,
        SpanRange(reference.start, reference.end - 1),
      );
    }
  }
  return result;
}

/// Marks plain web addresses outside code as links.
void annotateFogWebLinks(MutableDocument document) {
  for (final node in document) {
    if (node is! TextNode ||
        node.getMetadataValue('blockType') == codeAttribution) {
      continue;
    }
    for (final link in FogArticle.plainLinks(node.text.toPlainText())) {
      final overlapsExisting =
          Iterable<int>.generate(
            link.end - link.start,
            (i) => i + link.start,
          ).any(
            (offset) => node.text
                .getAllAttributionsAt(offset)
                .any(
                  (attr) => attr is LinkAttribution || attr == codeAttribution,
                ),
          );
      if (!overlapsExisting) {
        node.text.addAttribution(
          LinkAttribution.fromUri(link.article.url),
          SpanRange(link.start, link.end - 1),
        );
      }
    }
  }
}

class _FogReferenceTapHandler extends ContentTapDelegate {
  _FogReferenceTapHandler(
    this.document,
    this.references,
    this.navigate,
    this.managedTap,
    this.dismissSelection,
  );

  final Document document;
  final Map<String, List<FogReference>> references;
  final bool Function(FogReference) navigate;
  final bool Function(DocumentTapDetails) managedTap;
  final VoidCallback dismissSelection;

  FogReference? _reference(DocumentPosition? position) {
    final text = position?.nodePosition;
    if (position == null || text is! TextNodePosition) return null;
    for (final ref in references[position.nodeId] ?? const <FogReference>[]) {
      if (text.offset >= ref.start && text.offset < ref.end) return ref;
    }
    return null;
  }

  Uri? _webLink(DocumentPosition? position) {
    if (position == null || position.nodePosition is! TextNodePosition)
      return null;
    final node = document.getNodeById(position.nodeId);
    final offset = (position.nodePosition as TextNodePosition).offset;
    if (node is! TextNode || offset < 0 || offset >= node.text.length)
      return null;
    final link = node.text
        .getAllAttributionsAt(offset)
        .whereType<LinkAttribution>()
        .firstOrNull;
    if (link == null) return null;
    return FogArticle.fromUrl(link.plainTextUri)?.url;
  }

  Future<void> _open(Uri url) async {
    try {
      await launcher.launchUrl(url, webOnlyWindowName: '_blank');
    } on Exception {
      // An unavailable platform handler must not break the reader.
    }
  }

  @override
  MouseCursor? mouseCursorForContentHover(DocumentPosition position) =>
      _reference(position) != null || _webLink(position) != null
      ? SystemMouseCursors.click
      : null;

  @override
  TapHandlingInstruction onTap(DocumentTapDetails details) {
    if (managedTap(details)) return TapHandlingInstruction.halt;
    final position = details.documentLayout.getDocumentPositionAtOffset(
      details.layoutOffset,
    );
    final reference = _reference(position);
    if (reference != null && navigate(reference))
      return TapHandlingInstruction.halt;
    if (_webLink(position) case final url?) {
      dismissSelection();
      unawaited(_open(url));
      return TapHandlingInstruction.halt;
    }
    return TapHandlingInstruction.continueHandling;
  }
}
