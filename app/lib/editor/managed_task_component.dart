import 'package:flutter/material.dart';
import 'package:super_editor/super_editor.dart';

import '../theme/design_tokens.dart' show AppSpace;
import '../ui/components/managed_todo_badge.dart';
import 'managed_todo.dart';
import 'fog_task_component.dart' show FogTaskLine, fogCheckboxColumnWidth;

/// A paragraph's view model that also knows the task status. Its own type
/// makes the layout rebuild when a plain line becomes a task (or the status
/// changes) even though the text stays the same, as on an empty line.
/// The space above and below a managed task row. Cards draw the same row.
const managedTaskRowGap = EdgeInsets.symmetric(vertical: 1);

/// The corner of a managed task row's highlight.
const managedTaskRowRadius = BorderRadius.all(Radius.circular(10));

class ManagedTaskViewModel extends ParagraphComponentViewModel {
  ManagedTaskViewModel({
    required super.nodeId,
    super.createdAt,
    required super.text,
    required super.textStyleBuilder,
    super.opacity,
    required super.selectionColor,
    required this.status,
  });

  final ManagedTodoStatus status;

  @override
  ManagedTaskViewModel copy() =>
      internalCopy(
            ManagedTaskViewModel(
              nodeId: nodeId,
              createdAt: createdAt,
              text: text.copy(),
              textStyleBuilder: textStyleBuilder,
              opacity: opacity,
              selectionColor: selectionColor,
              status: status,
            ),
          )
          as ManagedTaskViewModel;

  @override
  bool operator ==(Object other) =>
      super == other && other is ManagedTaskViewModel && status == other.status;

  @override
  int get hashCode => super.hashCode ^ status.hashCode;
}

/// Reuses the SDK's editable TextComponent for all selection and IME work.
/// The checkbox and status badge sit outside the editable text.
class ManagedTaskComponentBuilder extends ParagraphComponentBuilder {
  ManagedTaskComponentBuilder(
    this.document,
    this.canChange,
    this.onChange, {
    this.dropBody = false,
    this.readOnly = false,
  });

  final Document document;
  final bool Function() canChange;
  final void Function(String, ManagedTodoStatus) onChange;
  final bool dropBody;

  /// A read-only view (a timeline card). Taps still come through
  /// [createTapDelegate]; the controls only look active when [canChange].
  final bool readOnly;
  final _badgeKeys = <String, GlobalKey>{};
  final _checkKeys = <String, GlobalKey>{};

  @override
  SingleColumnLayoutComponentViewModel? createViewModel(
    Document document,
    DocumentNode node,
  ) {
    final status = managedNodeStatus(node);
    if (status == null) return null;
    final base = super.createViewModel(document, node);
    if (base is! ParagraphComponentViewModel) return base;
    return base.internalCopy(
      ManagedTaskViewModel(
        nodeId: base.nodeId,
        createdAt: base.createdAt,
        text: base.text,
        textStyleBuilder: base.textStyleBuilder,
        opacity: base.opacity,
        selectionColor: base.selectionColor,
        status: status,
      ),
    );
  }

  @override
  Widget? createComponent(
    SingleColumnDocumentComponentContext context,
    SingleColumnLayoutComponentViewModel viewModel,
  ) {
    if (viewModel is! ParagraphComponentViewModel ||
        managedNodeStatus(document.getNodeById(viewModel.nodeId)) == null)
      return null;
    return _ManagedTaskComponent(
      key: context.componentKey,
      model: viewModel,
      document: document,
      dropBody: dropBody,
      interactive: !readOnly || canChange(),
      onCard: readOnly,
      badgeKey: _badgeKeys.putIfAbsent(viewModel.nodeId, GlobalKey.new),
      checkKey: _checkKeys.putIfAbsent(viewModel.nodeId, GlobalKey.new),
      onChange: (status) {
        if (canChange()) onChange(viewModel.nodeId, status);
      },
    );
  }

  ContentTapDelegate createTapDelegate(BuildContext context) =>
      _ManagedTaskTapDelegate(this, context);
}

class _ManagedTaskTapDelegate extends ContentTapDelegate {
  _ManagedTaskTapDelegate(this.owner, this.context);
  final ManagedTaskComponentBuilder owner;
  final BuildContext context;

  @override
  TapHandlingInstruction onTap(DocumentTapDetails details) {
    for (final MapEntry(key: id, value: key) in owner._checkKeys.entries) {
      final box = key.currentContext?.findRenderObject();
      if (box is! RenderBox ||
          !box.hasSize ||
          !(Offset.zero & box.size).contains(
            box.globalToLocal(details.globalOffset),
          )) {
        continue;
      }
      final status = managedNodeStatus(owner.document.getNodeById(id));
      if (status != null &&
          status != ManagedTodoStatus.cancelled &&
          owner.canChange()) {
        owner.onChange(
          id,
          status == ManagedTodoStatus.done
              ? ManagedTodoStatus.todo
              : ManagedTodoStatus.done,
        );
      }
      return TapHandlingInstruction.halt;
    }
    for (final MapEntry(key: id, value: key) in owner._badgeKeys.entries) {
      final box = key.currentContext?.findRenderObject();
      if (box is! RenderBox ||
          !box.hasSize ||
          !(Offset.zero & box.size).contains(
            box.globalToLocal(details.globalOffset),
          )) {
        continue;
      }
      final status = managedNodeStatus(owner.document.getNodeById(id));
      if (status != null && owner.canChange())
        _choose(id, status, details.globalOffset);
      return TapHandlingInstruction.halt;
    }
    return TapHandlingInstruction.continueHandling;
  }

  Future<void> _choose(
    String id,
    ManagedTodoStatus status,
    Offset anchor,
  ) async {
    final next = await showManagedTaskMenu(context, status, anchor);
    if (context.mounted &&
        next != null &&
        next != status &&
        managedNodeStatus(owner.document.getNodeById(id)) == status) {
      owner.onChange(id, next);
    }
  }
}

class _ManagedTaskComponent extends StatefulWidget {
  const _ManagedTaskComponent({
    super.key,
    required this.model,
    required this.document,
    required this.dropBody,
    required this.interactive,
    required this.onCard,
    required this.badgeKey,
    required this.checkKey,
    required this.onChange,
  });
  final ParagraphComponentViewModel model;
  final Document document;
  final bool dropBody;
  final bool interactive;
  final bool onCard;
  final GlobalKey badgeKey;
  final GlobalKey checkKey;
  final ValueChanged<ManagedTodoStatus> onChange;
  @override
  State<_ManagedTaskComponent> createState() => _ManagedTaskComponentState();
}

class _ManagedTaskComponentState extends State<_ManagedTaskComponent>
    with ProxyDocumentComponent<_ManagedTaskComponent>, ProxyTextComposable {
  final _textKey = GlobalKey<TextComponentState>();
  ManagedTodoStatus? _status;

  @override
  GlobalKey<State<StatefulWidget>> get childDocumentComponentKey => _textKey;
  @override
  TextComposable get childTextComposable => _textKey.currentState!;

  ManagedTodoStatus? get _current =>
      managedNodeStatus(widget.document.getNodeById(widget.model.nodeId));

  @override
  void initState() {
    super.initState();
    _status = _current;
    widget.document.addListener(_documentChanged);
  }

  @override
  void didUpdateWidget(covariant _ManagedTaskComponent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.document != oldWidget.document) {
      oldWidget.document.removeListener(_documentChanged);
      widget.document.addListener(_documentChanged);
    }
    _status = _current;
  }

  void _documentChanged(DocumentChangeLog change) {
    final next = _current;
    if (next != _status) setState(() => _status = next);
  }

  @override
  void dispose() {
    widget.document.removeListener(_documentChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final model = widget.model;
    final status = _status;
    final colors = Theme.of(context).colorScheme;
    // Drop bodies sit on the page surface at every width. Timeline cards are
    // surfaceContainerLow, so a card row steps up one tone to stay visible.
    final rowColor = widget.onCard
        ? colors.surfaceContainerHigh
        : colors.surfaceContainerLow;
    final closed = status != null && !status.isOpen;
    TextStyle titleStyle(Set<Attribution> attributions) {
      final base = model.textStyleBuilder(attributions);
      if (!closed) return base;
      return base.copyWith(color: colors.onSurfaceVariant);
    }

    // Line the checkbox and the badge up with the first text line, the same
    // way as a `- [ ]` row.
    final line = FogTaskLine.of(context, titleStyle({}), model.textDirection);
    // The checkbox and badge sit [FogTaskLine.checkShift] below the middle of
    // the line slot, on the letters. Take that much space from the top inset
    // and give it to the bottom, so the letters, checkbox and badge sit in the
    // middle of the highlight instead of low in it.
    final lift = line.checkShift.clamp(-AppSpace.xs, AppSpace.xs).toDouble();

    return Directionality(
      textDirection: model.textDirection,
      child: Padding(
        padding: managedTaskRowGap,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: rowColor,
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
                if (status != null)
                  SizedBox(
                    key: widget.checkKey,
                    width: fogCheckboxColumnWidth,
                    height: line.rowHeight,
                    child: Transform.translate(
                      offset: Offset(0, line.checkShift),
                      child: Checkbox(
                        value: status == ManagedTodoStatus.done,
                        semanticLabel:
                            Localizations.localeOf(context).languageCode == 'ja'
                            ? 'タスクを完了'
                            : 'Complete task',
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        onChanged:
                            !widget.interactive ||
                                status == ManagedTodoStatus.cancelled
                            ? null
                            : (value) => widget.onChange(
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
                      8,
                      line.textInset,
                    ),
                    child: TextComponent(
                      key: _textKey,
                      text: model.text,
                      textDirection: model.textDirection,
                      textAlign: model.textAlignment,
                      textStyleBuilder: titleStyle,
                      inlineWidgetBuilders: model.inlineWidgetBuilders,
                      textSelection: model.selection,
                      selectionColor: model.selectionColor,
                      highlightWhenEmpty: model.highlightWhenEmpty,
                      underlines: model.createUnderlines(),
                    ),
                  ),
                ),
                if (status != null)
                  SizedBox(
                    height: line.rowHeight,
                    child: Center(
                      child: Transform.translate(
                        offset: Offset(0, line.checkShift),
                        child: ManagedTodoBadge(
                          status,
                          key: widget.badgeKey,
                          onChange: widget.interactive ? widget.onChange : null,
                          showMenuIndicator: widget.interactive,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
