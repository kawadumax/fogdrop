// Source scanner for the design-token rules in documents/design-tokens.md.
//
// It reads the Dart files under lib/ as text and counts places that write
// raw spacing, radius, text-size, font-weight, color or transparency values
// instead of using the tokens in lib/theme/design_tokens.dart.
// Comments and string contents are ignored.

import 'dart:io';

/// One design rule: what it looks for and what to use instead.
class DesignRule {
  const DesignRule(this.id, this.fix, this.find);

  final String id;

  /// What to write instead, shown when the rule fails.
  final String fix;

  /// Returns the offsets of every violation in [code] (comments and strings
  /// already blanked out).
  final Iterable<int> Function(String code) find;
}

/// A violation found in one file.
class DesignViolation {
  const DesignViolation(this.rule, this.path, this.line, this.text);

  final String rule;
  final String path;
  final int line;
  final String text;

  @override
  String toString() => '$path:$line  ${text.trim()}';
}

final _number = RegExp(r'(?<![\w.$])(\d+\.\d+|\d+|\.\d+)(?![\w.])');

bool _hasNonZeroNumber(String args) =>
    _number.allMatches(args).any((m) => double.parse(m.group(1)!) != 0);

/// Finds `name(` and yields (start offset, argument text) for each call.
Iterable<(int, String)> _calls(String code, RegExp name) sync* {
  for (final m in name.allMatches(code)) {
    final open = code.indexOf('(', m.end - 1);
    if (open < 0) continue;
    var depth = 0;
    for (var i = open; i < code.length; i++) {
      final c = code[i];
      if (c == '(') depth++;
      if (c == ')') {
        depth--;
        if (depth == 0) {
          yield (m.start, code.substring(open + 1, i));
          break;
        }
      }
    }
  }
}

Iterable<int> _callsWithNumbers(String code, RegExp name) => _calls(
  code,
  name,
).where((call) => _hasNonZeroNumber(call.$2)).map((call) => call.$1);

Iterable<int> _matches(String code, RegExp pattern) =>
    pattern.allMatches(code).map((m) => m.start);

final _sizedBoxDimension = RegExp(
  r'\b(width|height)\s*:\s*(\d+\.\d+|\d+|\.\d+)(?![\w.])',
);

/// The rules, in the order they are reported.
final designRules = <DesignRule>[
  DesignRule(
    'spacing',
    'Use AppSpace (2 / 4 / 8 / 12 / 16 / 24 / 32) instead of a number in '
        'EdgeInsets or a spacing SizedBox. EdgeInsets.zero is fine.',
    (code) => [
      ..._callsWithNumbers(
        code,
        RegExp(
          r'\bEdgeInsets(Directional)?\.(all|only|symmetric|fromLTRB|fromSTEB)\(',
        ),
      ),
      // A SizedBox without a child is a gap between widgets.
      ..._calls(code, RegExp(r'\bSizedBox\('))
          .where((call) {
            final args = call.$2;
            if (args.contains('child:')) return false;
            return _sizedBoxDimension
                .allMatches(args)
                .any((m) => double.parse(m.group(2)!) != 0);
          })
          .map((call) => call.$1),
    ],
  ),
  DesignRule(
    'radius',
    'Use AppRadius (control 4, card 4, menu 12, sheet 16, or StadiumBorder '
        'for tags) instead of a number.',
    (code) => _callsWithNumbers(
      code,
      RegExp(r'\b(BorderRadius|Radius)\.(circular|elliptical)\('),
    ),
  ),
  DesignRule(
    'font-size',
    'Use a AppText style (badge 11, caption 13, body 14, content 16, '
        'title 20) or the theme textTheme instead of fontSize: <number>.',
    (code) => _matches(code, RegExp(r'\bfontSize\s*:\s*\d')),
  ),
  DesignRule(
    'font-weight',
    'Use AppWeight.regular or AppWeight.medium. No bold: emphasise with '
        'color or spacing first.',
    (code) => _matches(code, RegExp(r'\bFontWeight\.\w+')),
  ),
  DesignRule(
    'font-family',
    'Use AppText.monoFamily (or AppText.code) for code, and the theme font '
        'otherwise. A font name in a string, such as \'monospace\', is not '
        'bundled on Web and silently falls back to the body face.',
    (code) => _matches(code, RegExp(r"""\bfontFamily\s*:\s*['"]""")),
  ),
  DesignRule(
    'color',
    'Use context.appColors (or Theme.of(context).colorScheme) instead of '
        'Color(...) or Colors.* (Colors.transparent is fine). A new color '
        'goes into AppColors or the palette in lib/theme/.',
    (code) => _matches(
      code,
      RegExp(
        r'(?<![\w.])(Color\(|Color\.from(ARGB|RGBO)\(|Colors\.(?!transparent\b)\w+)',
      ),
    ),
  ),
  DesignRule(
    'alpha',
    'Do not fade colors with withAlpha / withValues / withOpacity. Use '
        'appColors.textSecondary or textDisabled, or add a named color to '
        'AppColors.',
    (code) => _matches(code, RegExp(r'\.(withAlpha|withValues|withOpacity)\(')),
  ),
  DesignRule(
    'elevation',
    'Keep surfaces flat. Shadows belong to menus and are set in the theme, '
        'not with elevation: <number>.',
    (code) => _matches(code, RegExp(r'\belevation\s*:\s*[1-9]')),
  ),
];

/// Folders and files that may define raw values: the tokens and the theme
/// themselves, and generated code.
bool isDesignRuleExempt(String path) =>
    path.startsWith('lib/theme/') ||
    path.startsWith('lib/l10n/') ||
    path.endsWith('.g.dart') ||
    path.endsWith('.freezed.dart');

/// Replaces comments and the contents of string literals with spaces,
/// keeping line breaks so that offsets still map to the same lines.
String blankCommentsAndStrings(String source) {
  final out = StringBuffer();
  var i = 0;
  final n = source.length;

  void blank(int end) {
    for (; i < end && i < n; i++) {
      out.write(source[i] == '\n' ? '\n' : ' ');
    }
  }

  while (i < n) {
    final c = source[i];
    final next = i + 1 < n ? source[i + 1] : '';
    if (c == '/' && next == '/') {
      final end = source.indexOf('\n', i);
      blank(end < 0 ? n : end);
    } else if (c == '/' && next == '*') {
      final end = source.indexOf('*/', i + 2);
      blank(end < 0 ? n : end + 2);
    } else if (c == "'" || c == '"') {
      final raw = i > 0 && source[i - 1] == 'r';
      final triple = source.startsWith(c * 3, i);
      final quote = triple ? c * 3 : c;
      out.write(quote);
      i += quote.length;
      while (i < n && !source.startsWith(quote, i)) {
        if (!raw && source[i] == r'\' && i + 1 < n) {
          blank(i + 2);
          continue;
        }
        if (!triple && source[i] == '\n') break;
        blank(i + 1);
      }
      if (source.startsWith(quote, i)) {
        out.write(quote);
        i += quote.length;
      }
    } else {
      out.write(c);
      i++;
    }
  }
  return out.toString();
}

/// Scans every Dart file under [appRoot]/lib and returns the violations.
List<DesignViolation> scanDesignRules(Directory appRoot) {
  final lib = Directory('${appRoot.path}/lib');
  final violations = <DesignViolation>[];
  final files =
      lib
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  for (final file in files) {
    final path = file.path
        .substring(appRoot.path.length + 1)
        .replaceAll(r'\', '/');
    if (isDesignRuleExempt(path)) continue;
    final source = file.readAsStringSync();
    final code = blankCommentsAndStrings(source);
    final lines = source.split('\n');
    for (final rule in designRules) {
      for (final offset in rule.find(code)) {
        final line = '\n'.allMatches(code.substring(0, offset)).length + 1;
        violations.add(DesignViolation(rule.id, path, line, lines[line - 1]));
      }
    }
  }
  return violations;
}

/// Counts violations as {rule: {path: count}}.
Map<String, Map<String, int>> countByRuleAndFile(
  List<DesignViolation> violations,
) {
  final counts = <String, Map<String, int>>{
    for (final rule in designRules) rule.id: <String, int>{},
  };
  for (final v in violations) {
    counts[v.rule]!.update(v.path, (c) => c + 1, ifAbsent: () => 1);
  }
  return counts;
}
