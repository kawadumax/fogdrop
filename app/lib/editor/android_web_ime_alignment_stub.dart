import 'package:flutter/widgets.dart';
import 'package:super_editor/super_editor.dart';

RichEditorImeAlignment? createRichEditorImeAlignment(
  FocusNode focusNode, {
  required String inputRole,
}) => null;

abstract class RichEditorImeAlignment extends DeltaTextInputClientDecorator {
  void dispose();
}
