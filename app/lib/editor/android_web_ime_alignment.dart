import 'dart:js_interop';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:super_editor/super_editor.dart';
import 'package:web/web.dart' as web;

RichEditorImeAlignment? createRichEditorImeAlignment(
  FocusNode focusNode, {
  required String inputRole,
}) {
  if (defaultTargetPlatform != TargetPlatform.android ||
      !inputRole.startsWith('fogdrop-draft-')) {
    return null;
  }
  return RichEditorImeAlignment._(focusNode);
}

/// Aligns Blink's native composition marker with the first painted line.
///
/// Super Editor prepends an invisible ". " to its IME text so backspace
/// works at the beginning of a paragraph. Chrome can paint the IME's colored
/// clause markers on the otherwise transparent textarea. Its first line then
/// starts one sentinel width too far right relative to the Flutter document.
/// Leave the colored markers, input state, and Flutter painting intact.
class RichEditorImeAlignment extends DeltaTextInputClientDecorator {
  RichEditorImeAlignment._(this._focus) {
    _focus.addListener(_handleFocusChange);
  }

  static const _sentinel = '. ';
  static const _indent = 'text-indent';
  final FocusNode _focus;
  web.HTMLTextAreaElement? _field;
  String _previousIndent = '';
  String _previousPriority = '';
  String? _appliedIndent;
  late final JSFunction _finish = ((web.Event _) => _restore()).toJS;

  @override
  set client(DeltaTextInputClient? next) {
    if (next == null) _restore();
    super.client = next;
  }

  @override
  void updateEditingValueWithDeltas(List<TextEditingDelta> deltas) {
    if (deltas.isNotEmpty) {
      final delta = deltas.last;
      if (_focus.hasPrimaryFocus &&
          delta.oldText.startsWith(_sentinel) &&
          delta.composing.isValid &&
          !delta.composing.isCollapsed) {
        _alignActiveField();
      } else {
        _restore();
      }
    }
    super.updateEditingValueWithDeltas(deltas);
  }

  void _alignActiveField() {
    final active = web.document.activeElement;
    if (active == null ||
        !active.isA<web.HTMLTextAreaElement>() ||
        !active.classList.contains('flt-text-editing') ||
        active.parentElement?.localName != 'flt-text-editing-host') {
      _restore();
      return;
    }
    final field = active as web.HTMLTextAreaElement;
    if (_field == field) return;
    _restore();
    if (!field.value.startsWith(_sentinel)) return;

    final style = web.window.getComputedStyle(field);
    // The sentinel goes at the start of the left-to-right proxy text.
    if (style.direction != 'ltr') return;
    final canvas =
        web.document.createElement('canvas') as web.HTMLCanvasElement;
    final painter = canvas.getContext('2d');
    if (painter == null) return;
    final context = painter as web.CanvasRenderingContext2D;
    context.font =
        '${style.fontStyle} ${style.fontWeight} ${style.fontSize} ${style.fontFamily}';
    final width = context.measureText(_sentinel).width;
    if (!width.isFinite || width <= 0) return;

    _field = field;
    _previousIndent = field.style.getPropertyValue(_indent);
    _previousPriority = field.style.getPropertyPriority(_indent);
    field.style.setProperty(_indent, '${-width}px', _previousPriority);
    _appliedIndent = field.style.getPropertyValue(_indent);
    field.addEventListener('compositionend', _finish);
    field.addEventListener('blur', _finish);
  }

  void _handleFocusChange() {
    if (!_focus.hasPrimaryFocus) _restore();
  }

  void _restore() {
    final field = _field;
    if (field == null) return;
    _field = null;
    field.removeEventListener('compositionend', _finish);
    field.removeEventListener('blur', _finish);
    if (field.style.getPropertyValue(_indent) == _appliedIndent) {
      if (_previousIndent.isEmpty) {
        field.style.removeProperty(_indent);
      } else {
        field.style.setProperty(_indent, _previousIndent, _previousPriority);
      }
    }
    _appliedIndent = null;
  }

  void dispose() {
    _focus.removeListener(_handleFocusChange);
    _restore();
  }
}
