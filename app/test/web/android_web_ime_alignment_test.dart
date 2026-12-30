@TestOn('browser')
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/editor/android_web_ime_alignment.dart';
import 'package:web/web.dart' as web;

const composing = TextEditingDeltaNonTextUpdate(
  oldText: '. 日本語',
  selection: TextSelection.collapsed(offset: 5),
  composing: TextRange(start: 2, end: 5),
);

void main() {
  testWidgets(
    'Android rich editor adjusts only its focused proxy and restores styles',
    (tester) async {
      final focus = FocusNode();
      await tester.pumpWidget(
        MaterialApp(
          home: Focus(focusNode: focus, child: const SizedBox()),
        ),
      );
      addTearDown(focus.dispose);
      focus.requestFocus();
      await tester.pump();
      expect(focus.hasPrimaryFocus, isTrue);

      final host = web.document.createElement('flt-text-editing-host');
      web.document.body!.appendChild(host);
      addTearDown(() => host.remove());
      final field =
          web.document.createElement('textarea') as web.HTMLTextAreaElement;
      host.appendChild(field);
      field.classList.add('flt-text-editing');
      field.style.font = '16px Arial';
      field.style.setProperty('text-indent', '2px', 'important');
      field.value = '. 日本語';
      field.focus();

      final align = createRichEditorImeAlignment(
        focus,
        inputRole: 'fogdrop-draft-test',
      )!;
      addTearDown(align.dispose);
      expect(createRichEditorImeAlignment(focus, inputRole: 'title'), isNull);

      align.updateEditingValueWithDeltas([composing]);
      final width = double.parse(field.style.textIndent.replaceAll('px', ''));
      expect(width, closeTo(-8.9, 0.8));
      expect(field.value, '. 日本語');
      expect(web.document.activeElement, field);
      expect(field.style.opacity, isEmpty);

      // Candidate changes keep the same styling, while native compositionend
      // (commit or cancellation) restores the original declaration.
      align.updateEditingValueWithDeltas([composing]);
      expect(field.style.textIndent, '${width}px');
      field.dispatchEvent(web.Event('compositionend'));
      expect(field.style.textIndent, '2px');
      expect(field.style.getPropertyPriority('text-indent'), 'important');

      align.updateEditingValueWithDeltas([composing]);
      expect(field.style.textIndent, isNot('2px'));
      field.blur();
      expect(field.style.textIndent, '2px');

      field.focus();
      field.value = '通常の入力欄';
      align.updateEditingValueWithDeltas([composing]);
      expect(field.style.textIndent, '2px');

      field.value = '. 日本語';
      field.classList.remove('flt-text-editing');
      align.updateEditingValueWithDeltas([composing]);
      expect(field.style.textIndent, '2px');

      field.classList.add('flt-text-editing');
      align.updateEditingValueWithDeltas([composing]);
      expect(field.style.textIndent, isNot('2px'));
      align.client = null; // Closing/switching the visual editor.
      expect(field.style.textIndent, '2px');
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'Windows web does not install the Android correction',
    (tester) async {
      final focus = FocusNode();
      addTearDown(focus.dispose);
      expect(
        createRichEditorImeAlignment(focus, inputRole: 'fogdrop-draft-test'),
        isNull,
      );
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );
}
