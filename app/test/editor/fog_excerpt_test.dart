import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/editor/fog_document.dart';
import 'package:fogdrop/editor/fog_excerpt.dart';
import 'package:fogdrop/editor/managed_todo.dart';
import 'package:fogdrop/editor/stored_body.dart';
import 'package:fogdrop/theme/design_tokens.dart';

String _document(String markdown) =>
    StoredBody.encodeDocument(FogDocuments.fromMarkdown(markdown)!)!;

String _plain(InlineSpan span) => span.toPlainText(includePlaceholders: false);

void main() {
  final colors = AppColors.of(ThemeData.light());
  const style = AppText.body;

  test('reads a document body without any Markdown syntax', () {
    final lines = FogExcerpt.lines(
      _document(
        '# Plan\n\n'
        '- [ ] buy **milk**\n'
        '- [x] call ~~Bob~~\n\n'
        'see [[Groceries]] and [site](https://example.com) `code`',
      ),
    )!;
    expect(lines.map((l) => l.kind), [
      FogExcerptKind.heading,
      FogExcerptKind.task,
      FogExcerptKind.task,
      FogExcerptKind.paragraph,
    ]);
    expect(lines[2].finished, isTrue);
    final text = lines
        .map((l) => _plain(FogExcerpt.span(l, style: style, colors: colors)))
        .join(' · ');
    expect(text, 'Plan · buy milk · call Bob · see Groceries and site code');
    for (final syntax in ['#', '- [', '**', '~~', '[[', '](', '`']) {
      expect(text, isNot(contains(syntax)));
    }
  });

  test('keeps marks as style and colors WikiLinks', () {
    final line = FogExcerpt.lines(_document('a **b** [[c]]'))!.single;
    final span =
        FogExcerpt.span(line, style: style, colors: colors) as TextSpan;
    final parts = span.children!.cast<TextSpan>();
    expect(parts.map((s) => s.text), ['a ', 'b', ' ', 'c']);
    expect(parts[1].style!.fontWeight, AppWeight.medium);
    expect(parts[3].style!.color, colors.link);
    expect(parts.every((s) => s.recognizer == null), isTrue);
  });

  test('lists get a bullet or a number, managed tasks their status', () {
    final lines = FogExcerpt.lines(
      _document('1. one\n2. two\n\n- dot\n\n- DONE finished'),
    )!;
    expect(
      lines.map(
        (l) => _plain(FogExcerpt.span(l, style: style, colors: colors)),
      ),
      ['1. one', '2. two', '• dot', 'finished'],
    );
    expect(lines.last.status, ManagedTodoStatus.done);
    expect(lines.last.finished, isTrue);
  });

  test('skips blocks that are only tags (the card shows them as chips)', () {
    final lines = FogExcerpt.lines(_document('#test #日記\n\nbody #test'))!;
    expect(lines.map((l) => l.plainText), ['body #test']);
  });

  test(
    'a line of hyphenated or non-Japanese tags is a tag line too (#163)',
    () {
      final lines = FogExcerpt.lines(_document('#foo-bar #한국어\n\nC# memo'))!;
      expect(lines.map((l) => l.plainText), ['C# memo']);
    },
  );

  test('skips empty blocks and rules, stops at four lines', () {
    final lines = FogExcerpt.lines(_document('a\n\n---\n\nb\n\nc\n\nd\n\ne'))!;
    expect(lines.map((l) => l.plainText), ['a', 'b', 'c', 'd']);
  });

  test('cuts long bodies near the character limit', () {
    final lines = FogExcerpt.lines(
      _document('${'x' * 150}\n\n${'y' * 150}\n\nz'),
    )!;
    expect(lines.length, 2);
    expect(
      lines.fold<int>(0, (n, l) => n + l.text.length),
      FogExcerpt.maxChars,
    );
  });

  test('code blocks show their first line only', () {
    final line = FogExcerpt.lines(_document('```\nfirst\nsecond\n```'))!.single;
    expect(line.kind, FogExcerptKind.code);
    expect(line.plainText, 'first');
  });

  test('reads Markdown bodies too', () {
    final lines = FogExcerpt.lines(StoredBody.encode('- [ ] task [[Link]]'))!;
    expect(lines.single.kind, FogExcerptKind.task);
    expect(
      _plain(FogExcerpt.span(lines.single, style: style, colors: colors)),
      'task Link',
    );
  });

  test('damaged and oldest bodies fall back to text (null)', () {
    expect(FogExcerpt.lines('${StoredBody.documentPrefix}{broken'), isNull);
    expect(FogExcerpt.lines('plain old row'), isNull);
  });
}
