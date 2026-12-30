import 'dart:convert';
import 'dart:io';

import 'package:fogdrop_cli/logseq_import.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

Future<void> main() async {
  final graph = await Directory.systemTemp.createTemp('fogdrop-cli-テスト-');
  final pages = await Directory.fromUri(graph.uri.resolve('pages/')).create();
  await Directory.fromUri(graph.uri.resolve('journals/')).create();
  await Directory.fromUri(pages.uri.resolve('inside/')).create();
  final source = File.fromUri(pages.uri.resolve('inside/Project___Memo.md'));
  await source.writeAsString('- 見出し\r\n  - [[別メモ]] #tag\r\n');
  await File.fromUri(
    pages.uri.resolve('alias.md'),
  ).writeAsString('title:: 名前\n- 下書き');
  await File.fromUri(
    graph.uri.resolve('journals/2026_12_06.md'),
  ).writeAsString('- 日誌');
  final invalid = File.fromUri(pages.uri.resolve('oversize.md'));
  await invalid.writeAsString('あ' * 7000);
  HttpServer? server;
  try {
    final plan = await planLogseq(graph, graphId: 'sample', section: 'all');
    check(
      plan.drops.length == 3 && plan.issues.length == 1,
      'Expected 3 candidates and 1 oversize issue',
    );
    check(
      plan.drops.any((p) => p.title == '名前'),
      'Page title property not applied',
    );
    check(
      plan.drops.any((p) => p.title == '2026-12-06'),
      'Journal date not preserved in title',
    );
    final memo = plan.drops.firstWhere((p) => p.title == 'Project/Memo');
    check(memo.body == await source.readAsString(), 'Markdown body changed');
    check(
      memo.id == stableImportId('sample', 'pages/inside/Project___Memo.md'),
      'ID not stable',
    );
    check(
      memo.id != stableImportId('different', memo.relative),
      'Graph identity ignored',
    );
    check(
      RegExp(
        r'^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$',
      ).hasMatch(memo.id),
      'ID must be a canonical v4-shaped UUID',
    );

    final help = await Process.run(Platform.resolvedExecutable, [
      'run',
      'bin/fogdrop.dart',
      'import',
      'logseq',
      '--help',
    ]);
    check(
      help.exitCode == 0 &&
          (help.stdout as String).contains('SAFE DEFAULT') &&
          (help.stdout as String).contains('EXIT STATUS') &&
          (help.stdout as String).contains(
            'earlier successful writes stay saved',
          ),
      'Help must advertise the dry-run default, exit codes and partial writes',
    );
    final common = [
      'run',
      'bin/fogdrop.dart',
      'import',
      'logseq',
      '--graph',
      graph.path,
    ];
    final preview = await Process.run(Platform.resolvedExecutable, common);
    check(
      preview.exitCode == 2 &&
          (preview.stdout as String).contains('DRY RUN (no writes): 3 Drops.'),
      'CLI dry run did not disclose partial import',
    );
    await invalid.delete();

    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final origin = 'http://127.0.0.1:${server.port}';
    var calls = 0;
    var changedSaw409 = false;
    final saved = <String, Object?>{};
    final active = server;
    active.listen((request) async {
      calls++;
      check(
        request.uri.path == '/api/v1/drops' && request.method == 'POST',
        'Invalid Worker API route',
      );
      check(
        request.headers.value('origin') == origin,
        'Origin not set correctly',
      );
      check(
        request.headers.value('authorization') == 'Bearer local-test-fixture',
        'Wrong local auth',
      );
      final value =
          jsonDecode(await utf8.decoder.bind(request).join())
              as Map<String, dynamic>;
      final id = value['id'] as String;
      final content = jsonEncode(value['content']);
      if (!saved.containsKey(id)) {
        saved[id] = content;
        request.response.statusCode = 201;
      } else if (saved[id] == content) {
        request.response.statusCode = 200;
      } else {
        request.response.statusCode = 409;
        changedSaw409 = true;
      }
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({'id': id}));
      await request.response.close();
    });

    Future<ProcessResult> apply() => Process.run(
      Platform.resolvedExecutable,
      [
        ...common,
        '--apply',
        '--local',
        '--target',
        origin,
        '--graph-id',
        'sample',
      ],
      environment: {'FOGDROP_LOCAL_TOKEN': 'local-test-fixture'},
    );

    final fresh = await apply();
    check(
      fresh.exitCode == 0 && (fresh.stdout as String).contains('Created: 3'),
      'Import did not create three Drops: ${fresh.stderr}',
    );
    final replay = await apply();
    check(
      replay.exitCode == 0 &&
          (replay.stdout as String).contains('already imported: 3'),
      'Retry duplicated or lost data',
    );
    await source.writeAsString('- new text');
    final conflict = await apply();
    check(
      conflict.exitCode == 2 &&
          changedSaw409 &&
          saved.length == 3 &&
          calls == 9,
      'Changed source did not yield a safe conflict',
    );
    check(
      (conflict.stderr as String).contains('not overwritten'),
      'Missing conflict guidance',
    );
    check(
      !((fresh.stdout as String) + (fresh.stderr as String)).contains(
        'local-test-fixture',
      ),
      'Auth leaked',
    );
  } finally {
    await server?.close(force: true);
    await graph.delete(recursive: true);
  }
  stdout.writeln('Logseq import smoke tests passed.');
}
