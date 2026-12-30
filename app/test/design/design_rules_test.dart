// Fails when code under lib/ writes raw spacing, radius, text size, font
// weight, color, transparency or elevation values instead of the design
// tokens in lib/theme/design_tokens.dart. See documents/design-tokens.md.
//
// Existing code is allowed up to the counts in design_rules_baseline.json
// (per rule and per file). The counts may only go down:
// - New code must use tokens, so any count above the baseline fails.
// - When you remove violations, lower the baseline with
//     FOGDROP_DESIGN_BASELINE=update flutter test test/design/design_rules_test.dart
//   (the update never raises a number or adds a file).
// Never raise a number in the baseline by hand to make this test pass.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'design_rules.dart';

const _baselinePath = 'test/design/design_rules_baseline.json';

void main() {
  test('lib/ uses design tokens (no new raw design values)', () {
    final appRoot = Directory.current;
    final violations = scanDesignRules(appRoot);
    final current = countByRuleAndFile(violations);
    final baselineFile = File('${appRoot.path}/$_baselinePath');
    final baseline = _readBaseline(baselineFile);

    final over = <String>[];
    final stale = <String>[];
    for (final rule in designRules) {
      final now = current[rule.id]!;
      final allowed = baseline[rule.id] ?? const <String, int>{};
      final paths = {...now.keys, ...allowed.keys}.toList()..sort();
      for (final path in paths) {
        final count = now[path] ?? 0;
        final limit = allowed[path] ?? 0;
        if (count > limit) {
          final lines = violations
              .where((v) => v.rule == rule.id && v.path == path)
              .map((v) => '      $v')
              .join('\n');
          over.add(
            '  [${rule.id}] $path: $count found, $limit allowed.\n'
            '    Fix: ${rule.fix}\n'
            '$lines',
          );
        } else if (count < limit) {
          stale.add('  [${rule.id}] $path: $count found, baseline says $limit');
        }
      }
    }

    if (stale.isNotEmpty &&
        Platform.environment['FOGDROP_DESIGN_BASELINE'] == 'update') {
      _writeLowered(baselineFile, baseline, current);
      stale.clear();
    }

    final problems = <String>[
      if (over.isNotEmpty)
        'New raw design values. Use the tokens in lib/theme/design_tokens.dart '
            '(documents/design-tokens.md):\n${over.join('\n')}',
      if (stale.isNotEmpty)
        'Fewer violations than the baseline allows. Good. Lower the baseline '
            'so they cannot come back:\n'
            '  FOGDROP_DESIGN_BASELINE=update flutter test '
            'test/design/design_rules_test.dart\n${stale.join('\n')}',
    ];
    if (problems.isNotEmpty) fail(problems.join('\n\n'));
  });
}

Map<String, Map<String, int>> _readBaseline(File file) {
  if (!file.existsSync()) return {};
  final json = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  final rules = json['rules'] as Map<String, dynamic>;
  return {
    for (final entry in rules.entries)
      entry.key: {
        for (final file in (entry.value as Map<String, dynamic>).entries)
          file.key: file.value as int,
      },
  };
}

/// Writes the baseline with each count lowered to the current one. Never
/// raises a count or adds a file.
void _writeLowered(
  File file,
  Map<String, Map<String, int>> baseline,
  Map<String, Map<String, int>> current,
) {
  final lowered = <String, Map<String, int>>{};
  for (final rule in designRules) {
    final allowed = baseline[rule.id] ?? const <String, int>{};
    final now = current[rule.id]!;
    final paths = allowed.keys.toList()..sort();
    lowered[rule.id] = {
      for (final path in paths)
        if ((now[path] ?? 0) > 0)
          path: (now[path] ?? 0) < allowed[path]! ? now[path]! : allowed[path]!,
    };
  }
  writeBaseline(file, lowered);
}

/// Keeps the format stable so diffs of the baseline stay readable.
void writeBaseline(File file, Map<String, Map<String, int>> counts) {
  final json = {
    'comment':
        'Existing raw design values allowed per rule and file. Numbers may '
        'only go down. See documents/design-tokens.md.',
    'rules': counts,
  };
  file.writeAsStringSync(
    '${const JsonEncoder.withIndent('  ').convert(json)}\n',
  );
}
