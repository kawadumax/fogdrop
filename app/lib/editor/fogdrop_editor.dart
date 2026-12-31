import 'package:flutter/material.dart';
import 'wiki_link_glyph.dart';
import 'package:flutter/services.dart';
import 'package:fogdrop/l10n/app_localizations.dart';
import 'package:fogdrop/plugins/daily_note_date.dart';
import 'package:super_editor/super_editor.dart';

import 'android_web_ime_alignment_stub.dart'
    if (dart.library.js_interop) 'android_web_ime_alignment.dart';
import 'fog_task_component.dart';
import 'fog_code_block.dart';
import 'fog_rule_component.dart';
import 'fog_block_shortcuts.dart';
import 'fog_document.dart';
import 'fog_draft_controller.dart';
import 'fog_live_references.dart';
import 'fog_markdown_menu.dart';
import 'fog_markdown_style.dart';
import 'laid_out_android_handles.dart';
import 'managed_todo.dart';
import 'managed_task_component.dart';
import 'wiki_link_tap.dart';

/// Places the document sliver and its actions in the surrounding Drop layout.
typedef DropEditorDock = Widget Function(Widget documentSliver, Widget actions);

/// The host supplies the calendar; invoking these actions only edits the draft.
class DailyNoteEditorActions {
  const DailyNoteEditorActions({
    required this.pickDate,
    this.now,
    this.todayLabel = '/today',
    this.dateLabel = '/date',
    this.menuLabel = 'Date links',
  });

  final Future<DateTime?> Function() pickDate;
  final DateTime Function()? now;
  final String todayLabel;
  final String dateLabel;
  final String menuLabel;
}

/// A Markdown-backed editor. The controller is the draft handed to existing
/// save, export, and tag-indexing code; it is not Super Editor's input client.
class FogdropEditor extends StatefulWidget {
  const FogdropEditor({
    super.key,
    required this.controller,
    this.compact = false,
    this.dropBody = false,
    this.growWithContent = false,
    this.asSliver = false,
    this.dropDock,
    this.readOnly = false,
    this.enabled = true,
    this.autofocus = false,
    this.captureChrome,
    this.onSubmitShortcut,
    this.dailyNoteActions,
    this.onOpenLink,
  }) : assert(!asSliver || (dropBody && captureChrome == null)),
       assert(dropDock == null || asSliver);

  final TextEditingController controller;
  final bool compact;
  final bool dropBody;

  /// Invoked by Ctrl+Enter only while this editor owns keyboard focus.
  final VoidCallback? onSubmitShortcut;

  /// Within a bounded parent, use only the height required by the content.
  /// Super Editor scrolls internally once the bound is reached.
  final bool growWithContent;

  /// Use the surrounding CustomScrollView for the entire Drop document.
  final bool asSliver;
  final DropEditorDock? dropDock;
  final bool readOnly;
  final bool enabled;
  final bool autofocus;
  final FogCaptureChrome? captureChrome;
  final DailyNoteEditorActions? dailyNoteActions;

  /// Opens a tapped `[[Drop]]` by its title. Without it a tap on a link only
  /// places the caret, as anywhere else.
  final ValueChanged<String>? onOpenLink;

  @override
  State<FogdropEditor> createState() => _FogdropEditorState();
}

/// Extra chrome for the Fog composer only. Drop keeps its existing editor.
class FogCaptureChrome {
  const FogCaptureChrome({
    required this.hint,
    required this.submit,
    this.leading,
    this.feedback,
  });

  final String hint;
  final Widget submit;
  final Widget? leading;
  final Widget? feedback;

  /// [menu] (the visual editor's Markdown menu) takes the place of the
  /// mode button, which only source-mode content still shows.
  Widget actions(
    List<Widget> controls, {
    Widget? menu,
    String modeLabel = '',
    String? modeTooltip,
    IconData modeIcon = Icons.edit_note,
    VoidCallback? onModeChanged,
  }) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      const modeKey = ValueKey('fog-capture-mode');
      final tools = SingleChildScrollView(
        key: const ValueKey('fog-capture-tools-scroll'),
        scrollDirection: Axis.horizontal,
        child: Row(children: [if (leading != null) leading!, ...controls]),
      );
      final tooltip = modeTooltip ?? modeLabel;
      final mode = menu != null
          ? menu
          : width < 350
          ? IconButton(
              key: modeKey,
              tooltip: tooltip,
              icon: Icon(modeIcon, size: 20),
              onPressed: onModeChanged,
            )
          : Tooltip(
              message: tooltip,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: width * 0.36),
                child: TextButton(
                  key: modeKey,
                  onPressed: onModeChanged,
                  child: Text(
                    modeLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            );
      final post = ConstrainedBox(
        constraints: BoxConstraints(maxWidth: width * 0.48),
        child: submit,
      );
      if (width >= 210) {
        return Row(
          children: [
            Expanded(child: tools),
            const SizedBox(height: 24, child: VerticalDivider(width: 16)),
            mode,
            const SizedBox(width: 8),
            post,
          ],
        );
      }
      // Even an extremely narrow embedded pane keeps both actions visible.
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          tools,
          Wrap(
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [mode, post],
          ),
        ],
      );
    },
  );
}

const _submitShortcuts = [
  SingleActivator(LogicalKeyboardKey.enter, control: true),
  SingleActivator(LogicalKeyboardKey.numpadEnter, control: true),
];

bool _isSubmitShortcut(KeyEvent event) => _submitShortcuts.any(
  (key) => key.accepts(event, HardwareKeyboard.instance),
);

enum _DateCommand {
  today('/today', 0),
  yesterday('/yesterday', -1),
  tomorrow('/tomorrow', 1),
  date('/date', null);

  const _DateCommand(this.trigger, this.dayOffset);
  final String trigger;
  final int? dayOffset;

  String label(DailyNoteEditorActions actions) => switch (this) {
    today => actions.todayLabel,
    date => actions.dateLabel,
    _ => trigger,
  };

  Future<DateTime?> choose(DailyNoteEditorActions actions) async {
    final offset = dayOffset;
    if (offset == null) return actions.pickDate();
    final now = (actions.now ?? DateTime.now)();
    return DateTime(now.year, now.month, now.day + offset);
  }
}

_DateCommand? _typedDateCommand(String text, TextSelection selection) {
  if (!selection.isCollapsed || !selection.isValid) return null;
  final caret = selection.extentOffset;
  if (caret > text.length ||
      (caret < text.length && !RegExp(r'\s').hasMatch(text[caret]))) {
    return null;
  }
  for (final command in _DateCommand.values) {
    final start = caret - command.trigger.length;
    if (start >= 0 &&
        text.startsWith(command.trigger, start) &&
        (start == 0 || RegExp(r'\s').hasMatch(text[start - 1]))) {
      return command;
    }
  }
  return null;
}

TextRange _dateInsertRange(
  String body,
  TextSelection selection,
  _DateCommand command,
) => TextRange(
  start: _typedDateCommand(body, selection) == command
      ? selection.start - command.trigger.length
      : selection.start,
  end: selection.end,
);

String _dailyLink(DateTime day) => '[[date:${dailyNoteDateKey(day)}]]';

bool _isPlainEnter(KeyEvent event) =>
    const SingleActivator(
      LogicalKeyboardKey.enter,
    ).accepts(event, HardwareKeyboard.instance) ||
    const SingleActivator(
      LogicalKeyboardKey.numpadEnter,
    ).accepts(event, HardwareKeyboard.instance);

List<Widget> _dateButtons(
  DailyNoteEditorActions? actions,
  bool enabled,
  void Function(_DateCommand) invoke,
) => [
  if (actions != null)
    PopupMenuButton<_DateCommand>(
      key: const ValueKey('daily-note-editor-commands'),
      tooltip: actions.menuLabel,
      icon: const Icon(Icons.event, size: 18),
      enabled: enabled,
      requestFocus: false,
      onSelected: invoke,
      itemBuilder: (_) => [
        for (final command in _DateCommand.values)
          PopupMenuItem(value: command, child: Text(command.label(actions))),
      ],
    ),
];

class _FogdropEditorState extends State<FogdropEditor> {
  late MutableDocument? _document;
  bool _source = false;
  bool _incompatible = false;
  final _sourceFocus = FocusNode();
  bool _datePicking = false;

  @override
  void dispose() {
    _sourceFocus.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    if (widget.readOnly) {
      _source = true;
      _document = null;
    } else {
      _loadRich();
    }
  }

  void _loadRich() {
    final controller = widget.controller;
    // A Fog draft keeps the document itself. Its Markdown is only parsed
    // once, when an older or external Fog is first opened visually.
    _document = controller is FogDraftController
        ? switch (controller.document) {
            final document? => copyFogDocument(document),
            null => FogDocuments.fromMarkdown(controller.text),
          }
        : editableMarkdown(controller.text, preferDropVisual: widget.dropBody);
    _source = _document == null;
    _incompatible = _source;
  }

  TextStyle? _sourceStyle() {
    final body = Theme.of(context).textTheme.bodyLarge ?? const TextStyle();
    final locale = Localizations.maybeLocaleOf(context);
    if (widget.dropBody) {
      return appDocumentLocaleStyle(
        body.copyWith(
          height: dropBodyLineHeight,
          fontSize: MediaQuery.sizeOf(context).width < dropMobileBreakpoint
              ? dropMobileBodyFontSize
              : body.fontSize,
        ),
        locale,
      );
    }
    return locale?.languageCode == 'ja'
        ? appDocumentLocaleStyle(body, locale)
        : null;
  }

  Widget _sourceEditor() {
    final field = _markdownTextField();
    if (widget.onSubmitShortcut == null && widget.dailyNoteActions == null) {
      return field;
    }
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (_, event) {
        final value = widget.controller.value;
        final range = value.composing;
        if (widget.dailyNoteActions != null &&
            widget.enabled &&
            !widget.readOnly &&
            (!range.isValid || range.isCollapsed) &&
            (event is KeyDownEvent || event is KeyRepeatEvent) &&
            _isPlainEnter(event)) {
          final command = _typedDateCommand(value.text, value.selection);
          if (command != null) {
            if (event is KeyDownEvent) _insertSourceDate(command);
            return KeyEventResult.handled;
          }
        }
        if (widget.onSubmitShortcut == null || !_isSubmitShortcut(event)) {
          return KeyEventResult.ignored;
        }
        if (range.isValid && !range.isCollapsed) {
          return KeyEventResult.skipRemainingHandlers;
        }
        if (event is KeyDownEvent && widget.enabled && !widget.readOnly) {
          widget.onSubmitShortcut?.call();
        }
        return KeyEventResult.handled;
      },
      child: field,
    );
  }

  Widget _markdownTextField() => TextField(
    key: const ValueKey('markdown-source-field'),
    controller: widget.controller,
    focusNode: _sourceFocus,
    style: _sourceStyle(),
    cursorColor: Theme.of(context).colorScheme.onSurface,
    readOnly: widget.readOnly || !widget.enabled,
    autofocus: widget.autofocus,
    expands: !widget.growWithContent && !widget.asSliver,
    minLines: widget.growWithContent ? 1 : (widget.asSliver ? 4 : null),
    maxLines: null,
    textAlignVertical: TextAlignVertical.top,
    decoration: InputDecoration(
      hintText: widget.captureChrome?.hint,
      hintStyle: widget.captureChrome != null
          ? Theme.of(context).textTheme.bodyLarge?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              height: 1.45,
            )
          : null,
      border: widget.captureChrome != null ? InputBorder.none : null,
      contentPadding: widget.captureChrome != null
          ? const EdgeInsets.fromLTRB(12, 8, 12, 8)
          : widget.dropBody
          ? dropBodyContentPadding
          : null,
      labelText: widget.captureChrome != null
          ? null
          : widget.readOnly
          ? _editorCopy(context).editorMarkdownReadOnly
          : _editorCopy(context).editorMarkdownSource,
    ),
  );

  Future<void> _insertSourceDate(_DateCommand command) async {
    final actions = widget.dailyNoteActions;
    final controller = widget.controller;
    final value = controller.value;
    if (actions == null ||
        widget.readOnly ||
        !widget.enabled ||
        _datePicking ||
        (value.composing.isValid && !value.composing.isCollapsed)) {
      return;
    }
    final selection =
        value.selection.isValid && value.selection.end <= value.text.length
        ? value.selection
        : TextSelection.collapsed(offset: value.text.length);
    final range = _dateInsertRange(value.text, selection, command);
    _datePicking = true;
    try {
      final date = await command.choose(actions);
      if (!mounted ||
          date == null ||
          widget.dailyNoteActions == null ||
          !widget.enabled ||
          widget.readOnly ||
          !identical(widget.controller, controller) ||
          controller.value != value) {
        return;
      }
      final link = _dailyLink(date);
      controller.value = TextEditingValue(
        text: value.text.replaceRange(range.start, range.end, link),
        selection: TextSelection.collapsed(offset: range.start + link.length),
      );
      _sourceFocus.requestFocus();
    } finally {
      _datePicking = false;
    }
  }

  void _insertInSource({required bool task}) {
    final value = widget.controller.value;
    if (!widget.enabled ||
        (value.composing.isValid && !value.composing.isCollapsed)) {
      return;
    }
    final text = value.text;
    final selection = value.selection.isValid
        ? value.selection
        : TextSelection.collapsed(offset: text.length);
    late int start;
    late int end;
    late int caret;
    late String insertion;
    if (task) {
      final offset = selection.extentOffset;
      start = offset == 0 ? 0 : text.lastIndexOf('\n', offset - 1) + 1;
      end = start;
      final lineEnd = text.indexOf('\n', start);
      final line = text.substring(start, lineEnd < 0 ? text.length : lineEnd);
      if (RegExp(r'^\s*[-*+] \[([ xX])\](?: |$)').hasMatch(line)) {
        _sourceFocus.requestFocus();
        return;
      }
      insertion = '- [ ] ';
      caret = offset + insertion.length;
    } else {
      start = selection.start;
      end = selection.end;
      var selected = text.substring(start, end);
      if (selected.contains('\n')) {
        start = end = selection.extentOffset;
        selected = '';
      }
      insertion = '[[$selected]]';
      caret = start + (selected.isEmpty ? 2 : insertion.length);
    }
    widget.controller.value = TextEditingValue(
      text: text.replaceRange(start, end, insertion),
      selection: TextSelection.collapsed(offset: caret),
    );
    _sourceFocus.requestFocus();
  }

  void _insertManagedInSource() {
    final value = widget.controller.value;
    if (!widget.enabled ||
        (value.composing.isValid && !value.composing.isCollapsed))
      return;
    final text = value.text;
    final offset = value.selection.isValid
        ? value.selection.extentOffset.clamp(0, text.length)
        : text.length;
    final start = offset == 0 ? 0 : text.lastIndexOf('\n', offset - 1) + 1;
    final line = text.substring(start).split('\n').first;
    if (RegExp(
      r'^ {0,3}[-*+][ 	]+(TODO|DOING|DONE|CANCELLED)(?:[ 	]|$)',
    ).hasMatch(line))
      return;
    final checklist = RegExp(r'^[-*+] \[([ xX])\] ').firstMatch(line);
    final prefix = checklist == null
        ? '- TODO '
        : checklist.group(1) == ' '
        ? '- TODO '
        : '- DONE ';
    final end = start + (checklist?.end ?? 0);
    widget.controller.value = TextEditingValue(
      text: text.replaceRange(start, end, prefix),
      selection: TextSelection.collapsed(offset: start + prefix.length),
    );
    _sourceFocus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    if (_source) {
      if (widget.readOnly) {
        if (widget.dropDock case final dock?) {
          return dock(
            SliverToBoxAdapter(child: _sourceEditor()),
            const SizedBox.shrink(),
          );
        }
        return widget.asSliver
            ? SliverToBoxAdapter(child: _sourceEditor())
            : _sourceEditor();
      }
      final chrome = widget.captureChrome;
      if (chrome != null) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_incompatible)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(_editorCopy(context).editorSourcePreserves),
              ),
            Flexible(child: _sourceEditor()),
            if (chrome.feedback != null) chrome.feedback!,
            chrome.actions(
              [
                _managedInsertButton(
                  context,
                  widget.enabled,
                  _insertManagedInSource,
                ),
                _wikiLinkButton(
                  context,
                  widget.enabled,
                  () => _insertInSource(task: false),
                  key: const ValueKey('fog-insert-link'),
                ),
                ..._dateButtons(
                  widget.dailyNoteActions,
                  widget.enabled,
                  _insertSourceDate,
                ),
              ],
              modeLabel: _editorCopy(context).editorOpenVisual,
              modeIcon: Icons.edit_note,
              onModeChanged: widget.enabled ? () => setState(_loadRich) : null,
            ),
          ],
        );
      }
      if (widget.dropDock case final dock?) {
        return dock(
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_incompatible)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    child: Text(_editorCopy(context).editorSourcePreserves),
                  ),
                _sourceEditor(),
              ],
            ),
          ),
          _dropActions(
            primary: [
              ..._dropInsertButtons(
                context,
                widget.enabled,
                () => _insertInSource(task: true),
                _insertManagedInSource,
                () => _insertInSource(task: false),
              ),
              ..._dateButtons(
                widget.dailyNoteActions,
                widget.enabled,
                _insertSourceDate,
              ),
            ],
            mode: _dropModeButton(
              context,
              visual: false,
              onPressed: widget.enabled ? () => setState(_loadRich) : null,
            ),
          ),
        );
      }
      final sourceToolbar = Row(
        children: [
          ..._dateButtons(
            widget.dailyNoteActions,
            widget.enabled,
            _insertSourceDate,
          ),
          TextButton(
            onPressed: widget.enabled ? () => setState(_loadRich) : null,
            child: Text(_editorCopy(context).editorOpenVisual),
          ),
          if (_incompatible)
            Expanded(
              child: Text(
                _editorCopy(context).editorSourcePreserves,
                style: const TextStyle(fontSize: 12),
              ),
            ),
        ],
      );
      if (widget.asSliver) {
        return SliverMainAxisGroup(
          slivers: [
            SliverToBoxAdapter(child: sourceToolbar),
            SliverToBoxAdapter(child: _sourceEditor()),
          ],
        );
      }
      return Column(
        mainAxisSize: widget.growWithContent
            ? MainAxisSize.min
            : MainAxisSize.max,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          sourceToolbar,
          Flexible(
            fit: widget.growWithContent ? FlexFit.loose : FlexFit.tight,
            child: _sourceEditor(),
          ),
        ],
      );
    }

    return _RichDraft(
      document: _document!,
      controller: widget.controller,
      compact: widget.compact,
      dropBody: widget.dropBody,
      onSubmitShortcut: widget.onSubmitShortcut,
      growWithContent: widget.growWithContent,
      asSliver: widget.asSliver,
      dropDock: widget.dropDock,
      enabled: widget.enabled,
      autofocus: widget.autofocus,
      captureChrome: widget.captureChrome,
      dailyNoteActions: widget.dailyNoteActions,
      onOpenLink: widget.onOpenLink,
    );
  }
}

/// Quarantine source whose original meaning the editor can't safely retain.
/// Ordinary Drops may have terminal whitespace or Windows line endings.
@visibleForTesting
MutableDocument? editableMarkdown(
  String source, {
  bool preferDropVisual = false,
}) {
  // Preserve unusually long imports without eagerly laying them out or parsing
  // potential remote images in the sensitive notebook preview.
  if (source.length > 40000 ||
      source.contains('![') ||
      RegExp(r'^\s*\[[^\]\n]+\]:', multiLine: true).hasMatch(source)) {
    return null;
  }
  try {
    final doc = parseFogMarkdown(managedMarkdownForParsing(source));
    if (doc.any((node) => node is ImageNode)) return null;
    final tasks = ManagedTodos.inDocument(source, doc);
    if (tasks.isNotEmpty) {
      final visual = visualManagedTasks(doc, tasks);
      final output = serializeManagedDocument(visual);
      if (_safeManagedRoundTrip(source, output, visual)) return visual;
    }
    final rendered = serializeDocumentToMarkdown(
      doc,
      syntax: MarkdownSyntax.normal,
    );
    if (_sameWithTerminalLf(source, rendered) ||
        (doc.every(
              (node) =>
                  node is ListItemNode && node.type == ListItemType.unordered,
            ) &&
            _sameBulletList(source, rendered)) ||
        (preferDropVisual && _equivalentDropLayout(source, rendered, doc))) {
      return doc;
    }
  } on Object {
    // Unsupported input remains editable as unmodified Markdown.
  }
  return null;
}

bool _safeManagedRoundTrip(String source, String output, Document original) {
  List<String> lines(String value) => value
      .replaceAll('\r\n', '\n')
      .split('\n')
      .where((line) => line.trim().isNotEmpty)
      .map((line) => line.trimRight().replaceFirst(RegExp(r'^ *[-*+] +'), '- '))
      .toList();
  final a = lines(source), b = lines(output);
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  final parsed = parseFogMarkdown(output);
  final roundTrip = visualManagedTasks(
    parsed,
    ManagedTodos.inDocument(output, parsed),
  );
  final oldNodes = original.toList(), newNodes = roundTrip.toList();
  if (oldNodes.length != newNodes.length) return false;
  for (var i = 0; i < oldNodes.length; i++) {
    final old = oldNodes[i], next = newNodes[i];
    if (old.runtimeType != next.runtimeType ||
        !old.hasEquivalentContent(next) ||
        managedNodeStatus(old) != managedNodeStatus(next) ||
        (old is TaskNode && next is TaskNode && old.indent != next.indent)) {
      return false;
    }
  }
  return true;
}

bool _equivalentDropLayout(
  String source,
  String serialized,
  MutableDocument parsed,
) {
  // Super Editor serializes ordinary in-paragraph newlines with two trailing
  // spaces, and uses a uniform marker/indent for unordered lists. These are
  // allowed only if the reparsed document is identical in content and layout.
  List<String> lines(String text) => text
      .replaceAll('\r\n', '\n')
      .replaceFirst(RegExp(r'[ \t\n]+$'), '')
      .split('\n');
  final input = lines(source), output = lines(serialized);
  if (input.length != output.length) return false;
  final marker = RegExp(r'^( *)([-+*]) (.+)$');
  int? indentShift;
  for (var i = 0; i < input.length; i++) {
    final a = input[i], b = output[i];
    final left = marker.firstMatch(a), right = marker.firstMatch(b);
    if (left != null && right != null && left[3] == right[3]) {
      final shift = right[1]!.length - left[1]!.length;
      if (indentShift != null && indentShift != shift) return false;
      indentShift = shift;
      continue;
    }
    indentShift = null;
    if (a == b) continue;
    if (i + 1 < input.length &&
        a.isNotEmpty &&
        a.trimRight() == a &&
        input[i + 1].trim().isNotEmpty &&
        b == '$a  ') {
      continue;
    }
    return false;
  }

  // The serializer can canonicalize empty paragraph nodes at EOF, but must
  // not remove a blank paragraph separating real document content.
  List<DocumentNode> withoutTrailingBlankParagraphs(Document document) {
    final nodes = document.toList();
    while (nodes.length > 1 &&
        nodes.last is ParagraphNode &&
        (nodes.last as ParagraphNode).text.toPlainText().isEmpty) {
      nodes.removeLast();
    }
    return nodes;
  }

  final originalNodes = withoutTrailingBlankParagraphs(parsed);
  final roundTripNodes = withoutTrailingBlankParagraphs(
    parseFogMarkdown(serialized),
  );
  if (originalNodes.length != roundTripNodes.length) return false;
  for (var i = 0; i < originalNodes.length; i++) {
    final a = originalNodes[i], b = roundTripNodes[i];
    if (a.runtimeType != b.runtimeType || !a.hasEquivalentContent(b)) {
      return false;
    }
  }
  return true;
}

bool _sameWithTerminalLf(String left, String right) =>
    left == right || left == '$right\n' || right == '$left\n';

bool _sameBulletList(String source, String rendered) {
  // Super Editor renders "  * " at depth zero. A uniform indentation offset
  // and unordered marker style are harmless for an otherwise identical list.
  final linePattern = RegExp(r'^( *)([+*-]) (.*)$');
  List<(int, String)>? items(String text) {
    final lines =
        (text.endsWith('\n') ? text.substring(0, text.length - 1) : text).split(
          '\n',
        );
    final result = <(int, String)>[];
    for (final line in lines) {
      final match = linePattern.firstMatch(line);
      if (match == null) return null;
      result.add((match[1]!.length, match[3]!));
    }
    return result;
  }

  final a = items(source), b = items(rendered);
  if (a == null || b == null || a.length != b.length || a.isEmpty) return false;
  final shift = b.first.$1 - a.first.$1;
  for (var i = 0; i < a.length; i++) {
    if (a[i].$1 + shift != b[i].$1 || a[i].$2 != b[i].$2) return false;
  }
  return true;
}

class _RichDraft extends StatefulWidget {
  const _RichDraft({
    required this.document,
    required this.controller,
    required this.compact,
    required this.dropBody,
    required this.onSubmitShortcut,
    required this.growWithContent,
    required this.asSliver,
    required this.dropDock,
    required this.enabled,
    required this.autofocus,
    required this.captureChrome,
    required this.dailyNoteActions,
    required this.onOpenLink,
  });
  final MutableDocument document;
  final TextEditingController controller;
  final bool compact;
  final bool dropBody;
  final VoidCallback? onSubmitShortcut;
  final bool growWithContent;
  final bool asSliver;
  final DropEditorDock? dropDock;
  final bool enabled;
  final bool autofocus;
  final FogCaptureChrome? captureChrome;
  final DailyNoteEditorActions? dailyNoteActions;
  final ValueChanged<String>? onOpenLink;

  @override
  State<_RichDraft> createState() => _RichDraftState();
}

class _RichDraftState extends State<_RichDraft> {
  final _composer = MutableDocumentComposer();
  final _focus = FocusNode();
  final _layout = GlobalKey();
  static int _sessionIds = 0;
  final _inputRole = 'fogdrop-draft-${_sessionIds++}';
  late final _imeAlignment = createRichEditorImeAlignment(
    _focus,
    inputRole: _inputRole,
  );
  late final _editor =
      createDefaultDocumentEditor(
          document: widget.document,
          composer: _composer,
          isHistoryEnabled: true,
        )
        ..reactionPipeline.add(const FogBlockShortcutReaction())
        ..reactionPipeline.add(const FogLiveReferenceReaction());
  late final _ops = CommonEditorOperations(
    document: widget.document,
    editor: _editor,
    composer: _composer,
    documentLayoutResolver: () => _layout.currentState as DocumentLayout,
  );
  late final EditListener _watcher = FunctionalEditListener(_onEdit);
  late final _managedTasks = ManagedTaskComponentBuilder(
    widget.document,
    () => widget.enabled && !_isComposing,
    _setManagedStatus,
    dropBody: widget.dropBody,
  );
  late final _componentBuilders = [
    _managedTasks,
    const FogCodeBlockComponentBuilder(),
    const FogListItemComponentBuilder(),
    const FogHorizontalRuleComponentBuilder(),
    ...defaultComponentBuilders,
    FogTaskComponentBuilder(_editor),
  ];

  void _setManagedStatus(String id, ManagedTodoStatus status) {
    if (!widget.enabled || _isComposing) return;
    final node = widget.document.getNodeById(id);
    final previous = managedNodeStatus(node);
    if (node is! ParagraphNode || previous == null || previous == status)
      return;
    _editor.execute([
      ReplaceNodeRequest(
        existingNodeId: id,
        newNode: managedTaskNode(id, node.text, status),
      ),
    ]);
  }

  late final String _sourceAtOpen;
  late final String _renderedAtOpen;
  late Stylesheet _styles;
  // Theme and scale come in with the first build, through _style.
  final _composing = FogComposingPlugin(theme: ThemeData());
  ThemeData? _lastTheme;
  Locale? _lastLocale;
  bool? _lastDropBody;
  bool? _lastMobileDrop;
  TextScaler? _lastTextScaler;
  bool _datePicking = false;

  // For a Fog draft: what it opened with, to undo back to it exactly.
  String? _documentAtOpen;
  MutableDocument? _storedDocumentAtOpen;

  @override
  void initState() {
    super.initState();
    markLiveReferences(widget.document);
    _sourceAtOpen = widget.controller.text;
    if (widget.controller case final FogDraftController draft) {
      _renderedAtOpen = '';
      _documentAtOpen = FogDocumentCodec.encode(widget.document);
      _storedDocumentAtOpen = draft.document;
    } else {
      _renderedAtOpen = _serialize();
    }
    _editor.addListener(_watcher);
  }

  ExecutionInstruction _submitIfRequested({
    required SuperEditorContext editContext,
    required KeyEvent keyEvent,
  }) {
    if (!_isSubmitShortcut(keyEvent)) {
      return ExecutionInstruction.continueExecution;
    }
    final range = editContext.composer.composingRegion.value;
    if (range != null && !range.isCollapsed) {
      return ExecutionInstruction.blocked;
    }
    if (keyEvent is KeyDownEvent && widget.enabled) {
      widget.onSubmitShortcut?.call();
    }
    return ExecutionInstruction.haltExecution;
  }

  String _serialize() => serializeManagedDocument(widget.document);

  void _onEdit(List<EditEvent> events) {
    // The SDK reports undo with an empty event list after replaying history.
    if (events.isNotEmpty && !events.any((event) => event is DocumentEdit)) {
      return;
    }
    if (widget.controller case final FogDraftController draft) {
      // The document is saved as is; nothing is converted on the way out.
      if (FogDocumentCodec.encode(widget.document) == _documentAtOpen) {
        draft.restore(
          _sourceAtOpen,
          _storedDocumentAtOpen == null ? null : widget.document,
        );
      } else {
        draft.updateFromEditor(widget.document);
      }
      return;
    }
    final rendered = _serialize();
    // Focus, opening and undoing back to the initial state must not rewrite the
    // source; this also preserves a detached terminal LF on an untouched note.
    final next = rendered == _renderedAtOpen ? _sourceAtOpen : rendered;
    if (widget.controller.text != next) widget.controller.text = next;
  }

  void _style(
    ThemeData theme,
    Locale? locale,
    bool mobileDrop,
    TextScaler textScaler,
  ) {
    if (_lastTheme == theme &&
        _lastLocale == locale &&
        _lastTextScaler == textScaler &&
        _lastDropBody == widget.dropBody &&
        _lastMobileDrop == mobileDrop) {
      return;
    }
    _lastTheme = theme;
    _lastLocale = locale;
    _lastDropBody = widget.dropBody;
    _lastMobileDrop = mobileDrop;
    _lastTextScaler = textScaler;
    _composing.update(theme, textScaler);
    if (widget.compact) {
      _styles = fogMarkdownStyles(theme, reading: false, locale: locale);
      return;
    }
    if (widget.dropBody) {
      _styles = dropMarkdownStyles(theme, locale, mobile: mobileDrop);
      return;
    }
    _styles = defaultStylesheet.copyWith(
      documentPadding: const EdgeInsets.all(8),
      addRulesAfter: [fogCodeBlockStyleRule, fogComposingStyleRule(theme)],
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

  void _focusBody({bool placeAtEnd = false}) {
    final last = widget.document.getNodeAt(widget.document.nodeCount - 1);
    if (last != null &&
        (_composer.selection == null || (placeAtEnd && !_isComposing))) {
      _editor.execute([
        ChangeSelectionRequest(
          DocumentSelection.collapsed(
            position: DocumentPosition(
              nodeId: last.id,
              nodePosition: last.endPosition,
            ),
          ),
          SelectionChangeType.placeCaret,
          SelectionReason.userInteraction,
        ),
      ]);
    }
    _focus.requestFocus();
  }

  bool _isOnLink(Offset globalPosition) {
    if (widget.onOpenLink == null) return false;
    if (_layout.currentState case final DocumentLayout layout) {
      final offset = layout.getDocumentOffsetFromAncestorOffset(globalPosition);
      return wikiLinkAt(_editor.document, layout, offset) != null;
    }
    return false;
  }

  bool get _isComposing {
    final range = _composer.composingRegion.value;
    return range != null && !range.isCollapsed;
  }

  (TextNode, TextSelection)? _selectedDateNode() {
    final selection = _composer.selection;
    if (selection == null || selection.base.nodeId != selection.extent.nodeId) {
      return null;
    }
    final node = widget.document.getNodeById(selection.extent.nodeId);
    final base = selection.base.nodePosition;
    final extent = selection.extent.nodePosition;
    if (node is! TextNode ||
        base is! TextNodePosition ||
        extent is! TextNodePosition) {
      return null;
    }
    if (base.offset < 0 ||
        extent.offset < 0 ||
        base.offset > node.text.length ||
        extent.offset > node.text.length) {
      return null;
    }
    return (
      node,
      TextSelection(baseOffset: base.offset, extentOffset: extent.offset),
    );
  }

  ExecutionInstruction _confirmDateCommand({
    required SuperEditorContext editContext,
    required KeyEvent keyEvent,
  }) {
    if (!widget.enabled ||
        _isComposing ||
        (keyEvent is! KeyDownEvent && keyEvent is! KeyRepeatEvent) ||
        !_isPlainEnter(keyEvent)) {
      return ExecutionInstruction.continueExecution;
    }
    final selected = _selectedDateNode();
    if (selected == null) return ExecutionInstruction.continueExecution;
    final (node, selection) = selected;
    final command = _typedDateCommand(node.text.toPlainText(), selection);
    if (command == null) return ExecutionInstruction.continueExecution;
    if (keyEvent is KeyDownEvent) _insertRichDate(command);
    return ExecutionInstruction.haltExecution;
  }

  Future<void> _insertRichDate(_DateCommand command) async {
    final actions = widget.dailyNoteActions;
    if (actions == null || !widget.enabled || _datePicking || _isComposing) {
      return;
    }
    _focusBody();
    final picked = _selectedDateNode();
    if (picked == null) return;
    final (node, selection) = picked;
    final documentSelection = _composer.selection;
    final source = widget.controller.text;
    final range = _dateInsertRange(node.text.toPlainText(), selection, command);
    _datePicking = true;
    try {
      final date = await command.choose(actions);
      if (!mounted ||
          date == null ||
          widget.dailyNoteActions == null ||
          !widget.enabled ||
          _isComposing ||
          widget.controller.text != source ||
          _composer.selection != documentSelection ||
          widget.document.getNodeById(node.id) is! TextNode) {
        return;
      }
      final link = _dailyLink(date);
      DocumentPosition at(int offset) => DocumentPosition(
        nodeId: node.id,
        nodePosition: TextNodePosition(offset: offset),
      );
      _editor.execute([
        if (!range.isCollapsed)
          DeleteContentRequest(
            documentRange: DocumentRange(
              start: at(range.start),
              end: at(range.end),
            ),
          ),
        InsertTextRequest(
          documentPosition: at(range.start),
          textToInsert: link,
          attributions: const {},
        ),
        _placeCaret(node.id, range.start + link.length),
      ]);
      _focus.requestFocus();
    } finally {
      _datePicking = false;
    }
  }

  ChangeSelectionRequest _placeCaret(String id, int offset) =>
      ChangeSelectionRequest(
        DocumentSelection.collapsed(
          position: DocumentPosition(
            nodeId: id,
            nodePosition: TextNodePosition(offset: offset),
          ),
        ),
        SelectionChangeType.placeCaret,
        SelectionReason.userInteraction,
      );

  Future<void> _runMarkdownCommand(FogMarkdownCommand command) async {
    switch (command) {
      case FogMarkdownCommand.view:
        await showMarkdown(
          context,
          widget.controller is FogDraftController
              ? FogDraftController.markdownFor(widget.document)
              : _serialize(),
        );
      case FogMarkdownCommand.paste:
        final markdown = await askMarkdownToPaste(context);
        if (markdown == null || !mounted || !widget.enabled) return;
        // Let the dialog finish closing so the editor is laid out and
        // focusable again before the caret moves into the new blocks.
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted) return;
        _insertNodes(markdownToNodes(markdown));
    }
  }

  /// Puts pasted blocks after the caret's block (or at the end), replacing
  /// the caret's line when it is still empty.
  void _insertNodes(List<DocumentNode> nodes) {
    if (_isComposing || nodes.isEmpty) return;
    final document = widget.document;
    final at = _composer.selection?.extent.nodeId ?? document.last.id;
    final anchor = document.getNodeById(at) ?? document.last;
    final blank =
        anchor is ParagraphNode &&
        anchor.text.toPlainText().isEmpty &&
        (anchor.getMetadataValue('blockType') == null ||
            anchor.getMetadataValue('blockType') == paragraphAttribution);
    final last = nodes.last;
    _editor.execute([
      // Each block goes after the one before it, so they keep their order.
      for (var i = 0; i < nodes.length; i++)
        InsertNodeAfterNodeRequest(
          existingNodeId: i == 0 ? anchor.id : nodes[i - 1].id,
          newNode: nodes[i],
        ),
      if (blank) DeleteNodeRequest(nodeId: anchor.id),
      _placeCaret(last.id, last is TextNode ? last.text.length : 0),
    ]);
    _focus.requestFocus();
  }

  void _insertTask() {
    if (_isComposing) return;
    _focusBody();
    final position = _composer.selection?.extent;
    if (position == null) return;
    final node = widget.document.getNodeById(position.nodeId);
    if (node is ParagraphNode &&
        (node.getMetadataValue('blockType') == null ||
            node.getMetadataValue('blockType') == paragraphAttribution)) {
      // Convert a normal line in place, retaining its text and formatting.
      _editor.execute([ConvertParagraphToTaskRequest(nodeId: node.id)]);
    } else if (node != null) {
      // Do not replace a heading, task, or other structured block.
      final task = TaskNode(
        id: Editor.createNodeId(),
        text: AttributedText(),
        isComplete: false,
      );
      _editor.execute([
        InsertNodeAfterNodeRequest(existingNodeId: node.id, newNode: task),
        _placeCaret(task.id, 0),
      ]);
    }
  }

  void _insertManagedTodo() {
    if (_isComposing || !widget.enabled) return;
    _focusBody();
    final id = _composer.selection?.extent.nodeId;
    if (id == null) return;
    final node = widget.document.getNodeById(id);
    if (managedNodeStatus(node) != null) return;
    final normal =
        node is ParagraphNode &&
        (node.getMetadataValue('blockType') == null ||
            node.getMetadataValue('blockType') == paragraphAttribution);
    final bullet =
        node is ListItemNode &&
        node.type == ListItemType.unordered &&
        node.indent == 0;
    final checklist = node is TaskNode && node.indent == 0;
    final replace = normal || bullet || checklist;
    final status = checklist && node.isComplete
        ? ManagedTodoStatus.done
        : ManagedTodoStatus.todo;
    // Keeping the id lets undo return the caret to the same line. The task
    // view model has its own type, so even an empty line is redrawn at once.
    final newNode = managedTaskNode(
      replace ? id : Editor.createNodeId(),
      replace && node is TextNode ? node.text : AttributedText(),
      status,
    );
    _editor.execute([
      if (replace)
        ReplaceNodeRequest(existingNodeId: id, newNode: newNode)
      else
        InsertNodeAfterNodeRequest(existingNodeId: id, newNode: newNode),
      _placeCaret(newNode.id, 0),
    ]);
    _focus.requestFocus();
  }

  void _insertWikiLink() {
    if (_isComposing) return;
    _focusBody();
    final selection = _composer.selection;
    if (selection == null) return;
    final node = widget.document.getNodeById(selection.extent.nodeId);
    final extent = selection.extent.nodePosition;
    if (node is! TextNode || extent is! TextNodePosition) return;
    final base = selection.base.nodePosition;
    final baseOffset =
        selection.base.nodeId == node.id && base is TextNodePosition
        ? base.offset
        : extent.offset;
    final low = baseOffset < extent.offset ? baseOffset : extent.offset;
    final high = baseOffset > extent.offset ? baseOffset : extent.offset;
    final wrap =
        low < high &&
        !node.text.toPlainText().substring(low, high).contains('\n');
    final start = wrap ? low : extent.offset;
    InsertTextRequest insert(int offset, String text) => InsertTextRequest(
      documentPosition: DocumentPosition(
        nodeId: node.id,
        nodePosition: TextNodePosition(offset: offset),
      ),
      textToInsert: text,
      attributions: const {},
    );
    // Insert the delimiters around existing content, rather than replacing it.
    _editor.execute([
      if (wrap) ...[
        insert(high, ']]'),
        insert(start, '[['),
      ] else
        insert(start, '[[]]'),
      _placeCaret(node.id, wrap ? high + 4 : start + 2),
    ]);
  }

  void _format(Attribution attr) {
    _focus.requestFocus();
    if (_composer.selection == null) return;
    if (_composer.selection!.isCollapsed) {
      _ops.toggleComposerAttributions({attr});
    } else {
      _ops.toggleAttributionsOnSelection({attr});
    }
  }

  void _list() {
    // Like the TODO button: with no caret yet, start at the end of the body.
    if (_isComposing) return;
    _focusBody();
    final id = _composer.selection?.extent.nodeId;
    final node = id == null ? null : widget.document.getNodeById(id);
    if (node is ListItemNode) {
      _ops.convertToParagraph();
    } else if (node is ParagraphNode) {
      _ops.convertToListItem(ListItemType.unordered, node.text);
    }
    _focus.requestFocus();
  }

  void _heading() {
    final id = _composer.selection?.extent.nodeId;
    final node = id == null ? null : widget.document.getNodeById(id);
    if (node is ParagraphNode) {
      _editor.execute([
        ChangeParagraphBlockTypeRequest(
          nodeId: node.id,
          blockType: node.getMetadataValue('blockType') == header2Attribution
              ? paragraphAttribution
              : header2Attribution,
        ),
      ]);
    }
    _focus.requestFocus();
  }

  void _indent(bool increase) {
    final id = _composer.selection?.extent.nodeId;
    final node = id == null ? null : widget.document.getNodeById(id);
    if (node is ListItemNode) {
      _editor.execute([
        increase
            ? IndentListItemRequest(nodeId: node.id)
            : UnIndentListItemRequest(nodeId: node.id),
      ]);
    } else if (node is TaskNode) {
      // Checklist rows nest like bullets (#4); Super Editor keeps a row at
      // most one step deeper than the checklist row above it.
      _editor.execute([
        increase ? IndentTaskRequest(node.id) : UnIndentTaskRequest(node.id),
      ]);
    }
    _focus.requestFocus();
  }

  @override
  void dispose() {
    _imeAlignment?.dispose();
    _editor.removeListener(_watcher);
    _editor.dispose();
    _composer.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final mobileDrop =
        widget.dropBody &&
        MediaQuery.sizeOf(context).width < dropMobileBreakpoint;
    _style(
      theme,
      Localizations.maybeLocaleOf(context),
      mobileDrop,
      MediaQuery.textScalerOf(context),
    );
    final border = colors.outlineVariant;
    final editor = SuperEditor(
      key: const ValueKey('fogdrop-visual-editor'),
      editor: _editor,
      componentBuilders: _componentBuilders,
      contentTapDelegateFactories: [
        (_) => _managedTasks.createTapDelegate(context),
        if (widget.onOpenLink != null)
          (_) => WikiLinkTapDelegate(_editor.document, (title) {
            if (mounted) widget.onOpenLink?.call(title);
          }),
        superEditorLaunchLinkTapHandlerFactory,
      ],
      inputRole: _inputRole,
      imeOverrides: _imeAlignment,
      focusNode: _focus,
      documentLayoutKey: _layout,
      autofocus: widget.autofocus,
      stylesheet: _styles,
      plugins: {_composing},
      keyboardActions:
          widget.onSubmitShortcut == null && widget.dailyNoteActions == null
          ? null
          : [
              if (widget.onSubmitShortcut != null) _submitIfRequested,
              if (widget.dailyNoteActions != null) _confirmDateCommand,
              ...defaultImeKeyboardActions,
            ],
      shrinkWrap: widget.growWithContent,
      // Keep the platform's existing caret/selection layers and input handling.
      documentOverlayBuilders: [
        for (final overlay in defaultSuperEditorDocumentOverlayBuilders)
          switch (overlay) {
            DefaultCaretOverlayBuilder() => DefaultCaretOverlayBuilder(
              caretStyle: CaretStyle(width: 2, color: colors.onSurface),
            ),
            SuperEditorAndroidHandlesDocumentLayerBuilder() =>
              LaidOutAndroidHandlesLayerBuilder(caretColor: colors.onSurface),
            // iOS paints both its caret and handles with this same color.
            SuperEditorIosHandlesDocumentLayerBuilder() =>
              SuperEditorIosHandlesDocumentLayerBuilder(
                handleColor: colors.onSurface,
              ),
            _ => overlay,
          },
      ],
      selectionPolicies: const SuperEditorSelectionPolicies(
        clearSelectionWhenEditorLosesFocus: false,
        clearSelectionWhenImeConnectionCloses: false,
      ),
    );
    IconButton control(String label, IconData icon, VoidCallback action) =>
        IconButton(
          icon: Icon(icon, size: 18),
          tooltip: label,
          onPressed: widget.enabled ? action : null,
          visualDensity: VisualDensity.compact,
        );

    final chrome = widget.captureChrome;
    final labels = _editorCopy(context);
    final bullets = widget.dropBody
        // Drawn like the other dock buttons beside it.
        ? IconButton(
            key: const ValueKey('drop-insert-bullets'),
            icon: const Icon(Icons.format_list_bulleted, size: 20),
            tooltip: labels.editorBullets,
            onPressed: widget.enabled ? _list : null,
          )
        : control(labels.editorBullets, Icons.format_list_bulleted, _list);
    final indentControls = [
      control(
        labels.editorIndent,
        Icons.format_indent_increase,
        () => _indent(true),
      ),
      control(
        labels.editorOutdent,
        Icons.format_indent_decrease,
        () => _indent(false),
      ),
    ];
    final controls = <IconButton>[
      control(
        labels.editorBold,
        Icons.format_bold,
        () => _format(boldAttribution),
      ),
      control(
        labels.editorItalic,
        Icons.format_italic,
        () => _format(italicsAttribution),
      ),
      // A Drop keeps bullets out of the formatting group, which folds into
      // "…" on phones; they sit with the other list buttons instead.
      if (!widget.dropBody) bullets,
      if (chrome == null && !widget.dropBody) ...[
        _checkboxInsertButton(context, widget.enabled, _insertTask),
        _managedInsertButton(context, widget.enabled, _insertManagedTodo),
      ],
      if (!widget.compact) control(labels.editorHeading, Icons.title, _heading),
      // Fog composers are compact, but still need nesting (#4). The capture
      // sheet puts them after its own list buttons below.
      if (chrome == null) ...indentControls,
      if (!widget.compact) ...[
        control(labels.editorUndo, Icons.undo, () {
          _editor.undo();
          _focus.requestFocus();
        }),
        control(labels.editorRedo, Icons.redo, () {
          _editor.redo();
          _focus.requestFocus();
        }),
      ],
    ];
    final dateControls = _dateButtons(
      widget.dailyNoteActions,
      widget.enabled,
      _insertRichDate,
    );
    final markdownMenu = fogMarkdownMenu(
      context,
      enabled: widget.enabled,
      onSelected: _runMarkdownCommand,
    );
    final toolbar = chrome == null
        ? Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(children: [...dateControls, ...controls]),
                ),
              ),
              markdownMenu,
            ],
          )
        : chrome.actions([
            ...dateControls,
            _wikiLinkButton(
              context,
              widget.enabled,
              _insertWikiLink,
              key: const ValueKey('fog-insert-link'),
            ),
            ...controls,
            _checkboxInsertButton(context, widget.enabled, _insertTask),
            _managedInsertButton(context, widget.enabled, _insertManagedTodo),
            ...indentControls,
          ], menu: markdownMenu);

    if (widget.asSliver) {
      final dock = widget.dropDock;
      final tail = ValueListenableBuilder<TextEditingValue>(
        valueListenable: widget.controller,
        builder: (context, value, _) {
          final isEmpty = value.text.isEmpty;
          final hint =
              AppLocalizations.of(context)?.dropEditorPlaceholder ??
              'Start writing your Drop…';
          return GestureDetector(
            key: const ValueKey('drop-body-trailing-tap-zone'),
            behavior: HitTestBehavior.opaque,
            onTap: () => _focusBody(placeAtEnd: true),
            child: Container(
              constraints: BoxConstraints(minHeight: isEmpty ? 72 : 48),
              alignment: Alignment.topLeft,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: isEmpty
                  ? ListenableBuilder(
                      listenable: _focus,
                      builder: (context, _) => _focus.hasFocus
                          ? const SizedBox.shrink()
                          : Text(
                              hint,
                              style:
                                  (mobileDrop
                                          ? theme.textTheme.bodyLarge
                                          : theme.textTheme.bodyMedium)
                                      ?.copyWith(
                                        color: colors.onSurfaceVariant,
                                        fontSize: mobileDrop
                                            ? dropMobileBodyFontSize
                                            : null,
                                      ),
                            ),
                    )
                  : null,
            ),
          );
        },
      );
      final document = SliverMainAxisGroup(
        slivers: [
          if (dock == null) SliverToBoxAdapter(child: toolbar),
          FocusScope(
            includeSemantics: false,
            canRequestFocus: widget.enabled,
            descendantsAreFocusable: widget.enabled,
            child: SliverIgnorePointer(
              ignoring: !widget.enabled,
              sliver: editor,
            ),
          ),
          // The space under the last line belongs to the note: a tap there
          // puts the caret at the end. Long notes keep a small target.
          if (widget.dropBody && widget.enabled)
            SliverFillRemaining(hasScrollBody: false, child: tail),
        ],
      );
      return dock == null
          ? document
          : dock(
              document,
              _dropActions(
                primary: [
                  bullets,
                  ..._dropInsertButtons(
                    context,
                    widget.enabled,
                    _insertTask,
                    _insertManagedTodo,
                    _insertWikiLink,
                  ),
                  ...dateControls,
                ],
                formatting: controls,
                mode: markdownMenu,
              ),
            );
    }

    return Column(
      mainAxisSize: widget.growWithContent
          ? MainAxisSize.min
          : MainAxisSize.max,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (chrome == null) toolbar,
        Flexible(
          fit: widget.growWithContent ? FlexFit.loose : FlexFit.tight,
          child: FocusScope(
            canRequestFocus: widget.enabled,
            descendantsAreFocusable: widget.enabled,
            child: IgnorePointer(
              ignoring: !widget.enabled,
              child: DecoratedBox(
                decoration: chrome != null
                    ? const BoxDecoration()
                    : BoxDecoration(
                        border: Border.all(color: border),
                        borderRadius: BorderRadius.circular(8),
                      ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: widget.growWithContent ? 48 : 0,
                  ),
                  child: Semantics(
                    container: true,
                    identifier: 'fogdrop-visual-editor',
                    label: widget.compact ? 'Edit Fog body' : 'Edit Drop body',
                    onTap: widget.enabled ? _focusBody : null,
                    child: Stack(
                      fit: widget.growWithContent
                          ? StackFit.passthrough
                          : StackFit.expand,
                      children: [
                        Listener(
                          behavior: HitTestBehavior.translucent,
                          onPointerDown: widget.enabled && !_focus.hasFocus
                              ? (event) {
                                  // A tap that opens a link shouldn't raise
                                  // the keyboard on its way out.
                                  if (!_isOnLink(event.position)) {
                                    _focusBody();
                                  }
                                }
                              : null,
                          child: editor,
                        ),
                        if (widget.compact)
                          Positioned(
                            top: chrome == null ? 10 : 8,
                            left: chrome == null ? 13 : 12,
                            right: 12,
                            child: IgnorePointer(
                              child: ExcludeSemantics(
                                child: ValueListenableBuilder<TextEditingValue>(
                                  valueListenable: widget.controller,
                                  builder: (_, value, _) => value.text.isEmpty
                                      ? Text(
                                          chrome?.hint ?? 'Fog',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: chrome == null
                                              ? TextStyle(color: border)
                                              : theme.textTheme.bodyLarge
                                                    ?.copyWith(
                                                      color: colors
                                                          .onSurfaceVariant,
                                                      height: 1.45,
                                                    ),
                                        )
                                      : const SizedBox.shrink(),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (chrome?.feedback case final feedback?) feedback,
        if (chrome != null) toolbar,
      ],
    );
  }
}

AppLocalizations _editorCopy(BuildContext context) =>
    AppLocalizations.of(context) ?? lookupAppLocalizations(const Locale('en'));

IconButton _checkboxInsertButton(
  BuildContext context,
  bool enabled,
  VoidCallback action,
) => IconButton(
  key: const ValueKey('insert-checkbox'),
  tooltip: _editorCopy(context).editorAddCheckbox,
  icon: const Icon(Icons.check_box_outlined, size: 20),
  visualDensity: VisualDensity.compact,
  onPressed: enabled ? action : null,
);

IconButton _managedInsertButton(
  BuildContext context,
  bool enabled,
  VoidCallback action,
) => IconButton(
  key: const ValueKey('insert-managed-todo'),
  tooltip: _editorCopy(context).editorAddTask,
  icon: const Icon(Icons.fact_check_outlined, size: 20),
  visualDensity: VisualDensity.compact,
  onPressed: enabled ? action : null,
);

Widget _dropModeButton(
  BuildContext context, {
  required bool visual,
  VoidCallback? onPressed,
}) => IconButton(
  key: const ValueKey('drop-editor-mode'),
  tooltip: visual
      ? _editorCopy(context).editorOpenMarkdown
      : _editorCopy(context).editorOpenVisual,
  icon: Icon(visual ? Icons.code : Icons.edit_note, size: 20),
  onPressed: onPressed,
);

Widget _dropActions({
  required List<Widget> primary,
  Widget? mode,
  List<IconButton> formatting = const [],
}) => LayoutBuilder(
  builder: (context, constraints) {
    // On a phone the formatting group folds into "…" beside the other
    // buttons, and the row scrolls sideways rather than overflow when the
    // Save label beside it is long (#187).
    if (constraints.maxWidth < 410) {
      return Row(
        key: const ValueKey('drop-editor-actions'),
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ...primary,
                    if (formatting.isNotEmpty) _foldedFormatting(formatting),
                  ],
                ),
              ),
            ),
          ),
          ?mode,
        ],
      );
    }
    return Row(
      key: const ValueKey('drop-editor-actions'),
      children: [
        ...primary,
        Expanded(
          child: formatting.isEmpty
              ? const SizedBox.shrink()
              : SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(children: formatting),
                ),
        ),
        ?mode,
      ],
    );
  },
);

Widget _foldedFormatting(List<IconButton> formatting) => Builder(
  builder: (context) => PopupMenuButton<VoidCallback>(
    tooltip: AppLocalizations.of(context)?.dropFormatting ?? 'Formatting',
    icon: const Icon(Icons.more_horiz, size: 20),
    enabled: formatting.any((button) => button.onPressed != null),
    onSelected: (action) => action(),
    itemBuilder: (_) => [
      for (final button in formatting)
        PopupMenuItem(
          enabled: button.onPressed != null,
          value: button.onPressed,
          child: ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: button.icon,
            title: Text(button.tooltip!),
          ),
        ),
    ],
  ),
);

List<Widget> _dropInsertButtons(
  BuildContext context,
  bool enabled,
  VoidCallback task,
  VoidCallback trackedTask,
  VoidCallback link,
) {
  final l10n = AppLocalizations.of(context);
  return [
    IconButton(
      key: const ValueKey('drop-insert-todo'),
      tooltip: l10n?.dropInsertTodo ?? 'Insert checklist item',
      icon: const Icon(Icons.check_box_outlined, size: 20),
      onPressed: enabled ? task : null,
    ),
    _managedInsertButton(context, enabled, trackedTask),
    _wikiLinkButton(
      context,
      enabled,
      link,
      key: const ValueKey('drop-insert-link'),
    ),
  ];
}

/// Inserts `[[]]` with the caret between the brackets (or wraps the selected
/// text). The `[[ ]]` icon tells it apart from the app bar's backlinks
/// button, which uses the chain icon.
IconButton _wikiLinkButton(
  BuildContext context,
  bool enabled,
  VoidCallback link, {
  required Key key,
}) => IconButton(
  key: key,
  tooltip: AppLocalizations.of(context)?.dropInsertLink ?? 'Insert Drop link',
  icon: const WikiLinkGlyph(size: 20),
  onPressed: enabled ? link : null,
);
