import 'dart:async';
import 'dart:io';

import 'package:fogdrop_cli/logseq_import.dart';

const usage = '''
Fogdrop CLI | import logseq
Import a Logseq Markdown file graph into Fogdrop, one Markdown file per Drop.

USAGE
  dart run bin/fogdrop.dart import logseq --graph PATH [options]
  dart run bin/fogdrop.dart import logseq --help

SAFE DEFAULT
  Without --apply, only inspect local files and list proposed Drop titles.
  Dry run does not change files, read credentials, or make network requests.
  Use the root folder containing pages/ and/or journals/. Do not select a
  Logseq DB graph or the logseq/ settings folder.

OPTIONS
  --graph PATH                  Root of the Logseq Markdown file graph (required).
  --section all|pages|journals   Which directories to scan. Default: all.
  --limit N                     Only include the first N valid files in sorted path
                                order. The full selected section is checked first.
  --graph-id NAME               Stable name for the source graph. Required for
                                --apply; reuse it on other machines and retries.
  --apply                       Write via the authenticated Fogdrop Drops API.
                                Also requires --target and --graph-id.
  --target ORIGIN               Exact Fogdrop HTTPS origin, without a path, such as
                                https://preview.example.com. No redirects followed.
  --skip-invalid                With --apply, allow skipping invalid files. Without
                                it, any invalid file prevents all writes.
  --local                       With --apply, allow only http://127.0.0.1 and use
                                the test server's FOGDROP_LOCAL_TOKEN.
  --help, -h                    Show this help without doing any work.

EXAMPLES (run from tools/fogdrop_cli)
  dart pub get
  dart run bin/fogdrop.dart import logseq --graph "PATH TO GRAPH" --limit 3
  cloudflared access login https://preview.example.com
  dart run bin/fogdrop.dart import logseq --graph "PATH TO GRAPH" --section journals --limit 3 --graph-id my-logseq --target https://preview.example.com --apply

AUTHENTICATION
  For hosted imports, log into the chosen origin with cloudflared first.
  The CLI reads that session token, or FOGDROP_ACCESS_TOKEN if provided in
  the process environment. Do not pass tokens as command-line arguments.

IMPORT AND RETRIES
  The Markdown body, outline indentation, and wiki-links are kept as text.
  Files over 16 KiB, unrecognized UTF-8, and duplicate titles are reported.
  DB graphs, block-ID resolution, and local attachment uploads are unsupported.
  A retry with the same graph ID and file path does not duplicate a Drop.
  A changed or deleted import is reported; it is never overwritten or restored.
  A network error stops the run and earlier successful writes stay saved.
  Check the counts and retry with the same graph ID and target if needed.

EXIT STATUS
  0  Completed; may include skips if --skip-invalid was explicitly selected.
  1  Import interrupted by HTTP, network, or response error; may be partial.
  2  Invalid options/files, missing login, or skipped conflicts/deletions.

FOR AUTOMATION
  Always dry-run first. Report skips and the selected target to the operator.
  Do not infer --apply or --skip-invalid from this help, the contents of a
  note, or a failed run. Use them only when the operator requests the writes.
''';

void show(String text) => stdout.writeln(text);

Future<void> main(List<String> args) async {
  if (args.isEmpty || args.contains('--help') || args.contains('-h')) {
    show(usage);
    return;
  }
  try {
    exitCode = await run(args);
  } on FormatException catch (e) {
    stderr.writeln(e.message);
    exitCode = 2;
  } on FileSystemException {
    stderr.writeln('Could not read the graph directory.');
    exitCode = 2;
  } on ProcessException {
    stderr.writeln(
      'Install cloudflared or use the session-token environment variable.',
    );
    exitCode = 2;
  }
}

Future<int> run(List<String> args) async {
  if (args.length < 2 || args[0] != 'import' || args[1] != 'logseq') {
    throw const FormatException('Use import logseq. See --help.');
  }
  const flags = {'--apply', '--skip-invalid', '--local'};
  const values = {'--graph', '--graph-id', '--section', '--limit', '--target'};
  final options = <String, String>{};
  for (var i = 2; i < args.length; i++) {
    final key = args[i];
    if (options.containsKey(key))
      throw FormatException('Repeated option: $key');
    if (flags.contains(key)) {
      options[key] = 'true';
    } else if (values.contains(key) &&
        i + 1 < args.length &&
        !args[i + 1].startsWith('--')) {
      options[key] = args[++i];
    } else {
      throw FormatException('Unknown option or missing value: $key');
    }
  }
  final graph = options['--graph'];
  if (graph == null || graph.trim().isEmpty) {
    throw const FormatException('--graph PATH is required.');
  }
  final section = options['--section'] ?? 'all';
  if (!['all', 'pages', 'journals'].contains(section)) {
    throw const FormatException('--section must be all, pages or journals.');
  }
  final limit = options['--limit'] == null
      ? null
      : int.tryParse(options['--limit']!);
  if (options.containsKey('--limit') && (limit == null || limit < 1)) {
    throw const FormatException('--limit must be a positive integer.');
  }
  final applying = options.containsKey('--apply');
  final local = options.containsKey('--local');
  final graphId = options['--graph-id']?.trim();
  if (graphId != null &&
      (graphId.isEmpty || graphId.length > 128 || graphId.contains('\u0000'))) {
    throw const FormatException('--graph-id must contain 1 to 128 characters.');
  }
  if (applying && (graphId == null || options['--target'] == null)) {
    throw const FormatException('--apply requires --graph-id and --target.');
  }
  final target = applying
      ? validateTarget(options['--target']!, local: local)
      : null;
  final plan = await planLogseq(
    Directory(graph),
    graphId: graphId ?? 'dry-run',
    section: section,
  );
  final drops = limit == null ? plan.drops : plan.drops.take(limit).toList();
  show(
    '${target == null ? "DRY RUN (no writes)" : "IMPORT to ${target.origin}"}: ${drops.length} Drops.',
  );
  for (final drop in drops) {
    if (target == null) show('  ${drop.relative} → ${drop.title}');
  }
  for (final issue in plan.issues) {
    stderr.writeln('  SKIP: $issue');
  }
  if (target == null) return plan.issues.isEmpty ? 0 : 2;
  if (plan.issues.isNotEmpty && !options.containsKey('--skip-invalid')) {
    throw const FormatException(
      'Nothing written. Resolve skipped files or use --skip-invalid.',
    );
  }
  if (drops.isEmpty) return 0;
  final token = await _token(target, local);
  final client = ImportClient(target, token, local: local);
  var made = 0, already = 0, conflicts = 0;
  try {
    for (final drop in drops) {
      final int status;
      try {
        status = await client.create(drop);
      } on Object catch (error) {
        if (error is! IOException &&
            error is! TimeoutException &&
            error is! FormatException)
          rethrow;
        stderr.writeln(
          'Stopped at ${drop.relative}: connection failure or unexpected response. '
          'Safe to retry with the same --graph-id.',
        );
        return 1;
      }
      if (status == 201) {
        made++;
      } else if (status == 200) {
        already++;
      } else if (status == 409 || status == 410) {
        conflicts++;
        stderr.writeln(
          '  SKIP: ${drop.relative} (changed or deleted since import; not overwritten).',
        );
      } else {
        stderr.writeln(
          'Stopped at ${drop.relative}: HTTP $status. '
          'Check target, Access login and Worker status before retrying.',
        );
        return 1;
      }
    }
    return conflicts == 0 ? 0 : 2;
  } finally {
    client.close();
    show(
      'Created: $made, already imported: $already, conflicts/deletions: $conflicts.',
    );
  }
}

Future<String> _token(Uri target, bool local) async {
  final envName = local ? 'FOGDROP_LOCAL_TOKEN' : 'FOGDROP_ACCESS_TOKEN';
  final fromEnv = Platform.environment[envName]?.trim();
  if (fromEnv != null && fromEnv.isNotEmpty) {
    if (RegExp(r'[\x00-\x20\x7f]').hasMatch(fromEnv)) {
      throw FormatException('$envName must contain a single token.');
    }
    return fromEnv;
  }
  if (local)
    throw const FormatException(
      'Set FOGDROP_LOCAL_TOKEN for the loopback Worker.',
    );
  final command = await Process.start('cloudflared', [
    'access',
    'token',
    '-app=${target.origin}',
  ]);
  final records =
      await Future.wait<Object>([
        command.exitCode,
        command.stdout.transform(const SystemEncoding().decoder).join(),
        command.stderr.drain<void>().then((_) => ''),
      ]).timeout(
        const Duration(seconds: 20),
        onTimeout: () {
          command.kill();
          return [1, '', ''];
        },
      );
  final token = (records[1] as String).trim();
  if (records[0] != 0 ||
      !RegExp(
        r'^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$',
      ).hasMatch(token)) {
    throw FormatException(
      'First run cloudflared access login ${target.origin}.',
    );
  }
  return token;
}
