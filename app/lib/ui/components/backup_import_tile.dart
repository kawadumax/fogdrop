import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/drops_provider.dart';
import '../../providers/fogs_provider.dart';
import '../../repositories/backup_import.dart';
import '../../repositories/backup_import_repository.dart';
import '../../theme/design_tokens.dart';

/// Settings → Data: import a backup ZIP into this server, merging it with
/// what is already here (#19).
class BackupImportTile extends ConsumerStatefulWidget {
  const BackupImportTile({super.key});

  @override
  ConsumerState<BackupImportTile> createState() => _BackupImportTileState();
}

class _ImportChoice {
  ConflictRule rule = ConflictRule.newer;
  bool restoreDeleted = false;
  bool tagRestored = true;
}

class _BackupImportTileState extends ConsumerState<BackupImportTile> {
  bool busy = false;
  double? progress;

  String _text(String ja, String en) =>
      Localizations.localeOf(context).languageCode == 'ja' ? ja : en;

  Future<void> _import() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['zip'],
      withData: true,
    );
    final bytes = picked?.files.singleOrNull?.bytes;
    if (bytes == null || !mounted) return;
    setState(() => busy = true);
    final repository = BackupImportRepository(Uri.parse(Uri.base.origin));
    try {
      final archive = BackupArchive.read(bytes);
      final state = await repository.check(archive);
      final summary = planImport(
        archive,
        state,
        rule: ConflictRule.newer,
        restoreDeleted: false,
        tagRestored: false,
        now: DateTime.now().millisecondsSinceEpoch,
      ).summary;
      if (!mounted) return;
      final choice = await _confirm(summary);
      if (choice == null || !mounted) return;
      final plan = planImport(
        archive,
        state,
        rule: choice.rule,
        restoreDeleted: choice.restoreDeleted,
        tagRestored: choice.tagRestored,
        now: DateTime.now().millisecondsSinceEpoch,
      );
      setState(() => progress = 0);
      final result = await repository.run(
        archive,
        plan,
        progress: (value) {
          if (mounted) setState(() => progress = value);
        },
      );
      // Reload in place. Invalidating these providers would close the HTTP
      // client their notifier keeps, and the next load would fail.
      await Future.wait([
        ref.read(fogsProvider.notifier).refreshTimeline(),
        ref.read(dropsProvider.notifier).refreshDrops(),
      ]).catchError((_) => const <void>[]);
      _message(
        result.stale == 0
            ? _text(
                '取り込みました（${result.written} 件を書き込み）。',
                'Imported (${result.written} written).',
              )
            : _text(
                '${result.written} 件を書き込みました。${result.stale} 件は取り込み中にサーバー側で変わったため、まだです。同じ ZIP をもう一度取り込むと続きを進めます。',
                '${result.written} written. ${result.stale} changed on the server during the import and were left; import the same ZIP again to finish them.',
              ),
      );
    } on BackupImportException catch (error) {
      _message(switch (error.message) {
        'not_a_zip' || 'not_a_backup' || 'unexpected_file' => _text(
          'Fogdrop のバックアップ ZIP ではないため、取り込めませんでした。',
          'This is not a Fogdrop backup ZIP.',
        ),
        'too_large' => _text(
          'ZIP が大きすぎるため、取り込めませんでした（上限 64 MB）。',
          'The ZIP is too large to import (64 MB at most).',
        ),
        _ => _text(
          '取り込みが途中で止まりました。同じ ZIP をもう一度取り込むと続きから進めます。',
          'The import stopped. Import the same ZIP again to continue.',
        ),
      });
    } catch (_) {
      _message(
        _text(
          '取り込みが途中で止まりました。同じ ZIP をもう一度取り込むと続きから進めます。',
          'The import stopped. Import the same ZIP again to continue.',
        ),
      );
    } finally {
      repository.dispose();
      if (mounted) {
        setState(() {
          busy = false;
          progress = null;
        });
      }
    }
  }

  Future<_ImportChoice?> _confirm(ImportSummary summary) {
    final choice = _ImportChoice();
    return showDialog<_ImportChoice>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          title: Text(_text('バックアップを取り込む', 'Import a backup')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _text(
                    '新しいもの ${summary.fresh} 件・同じもの ${summary.identical} 件・競合 ${summary.conflicts} 件・このサーバーで削除済みのもの ${summary.deleted} 件',
                    '${summary.fresh} new, ${summary.identical} the same, ${summary.conflicts} conflicts, ${summary.deleted} deleted on this server',
                  ),
                ),
                const SizedBox(height: AppSpace.sm),
                Text(
                  _text(
                    'このサーバーにあって ZIP に無いものは、そのまま残ります。',
                    'Nothing on this server is removed.',
                  ),
                ),
                if (summary.conflicts > 0) ...[
                  const SizedBox(height: AppSpace.md),
                  Text(_text('競合したものは、どちらを残しますか', 'For conflicts, keep')),
                  const SizedBox(height: AppSpace.sm),
                  SegmentedButton<ConflictRule>(
                    segments: [
                      ButtonSegment(
                        value: ConflictRule.newer,
                        label: Text(_text('新しい方', 'Newer')),
                      ),
                      ButtonSegment(
                        value: ConflictRule.server,
                        label: Text(_text('サーバー', 'Server')),
                      ),
                      ButtonSegment(
                        value: ConflictRule.zip,
                        label: Text(_text('ZIP', 'ZIP')),
                      ),
                    ],
                    selected: {choice.rule},
                    onSelectionChanged: (value) =>
                        setDialog(() => choice.rule = value.single),
                  ),
                  const SizedBox(height: AppSpace.sm),
                  Text(
                    _text(
                      'もう一方も消さずに残します。Fog は #$conflictTag を付けた別の Fog に、Drop は本文の末尾に区切り線と #$conflictTag を付けて足します。',
                      'The other version is kept too: a Fog as another Fog tagged #$conflictTag, a Drop at the end of its text under a rule, tagged #$conflictTag.',
                    ),
                  ),
                ],
                if (summary.deleted > 0) ...[
                  const SizedBox(height: AppSpace.md),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      _text('削除済みのものを戻す', 'Bring back deleted items'),
                    ),
                    value: choice.restoreDeleted,
                    onChanged: (value) =>
                        setDialog(() => choice.restoreDeleted = value),
                  ),
                  if (choice.restoreDeleted)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        _text(
                          '戻したものに #$restoredTag を付ける',
                          'Tag them #$restoredTag',
                        ),
                      ),
                      value: choice.tagRestored,
                      onChanged: (value) =>
                          setDialog(() => choice.tagRestored = value ?? false),
                    ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(_text('キャンセル', 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, choice),
              child: Text(_text('取り込む', 'Import')),
            ),
          ],
        ),
      ),
    );
  }

  void _message(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final done = progress;
    return ListTile(
      leading: const Icon(Icons.file_upload),
      title: Text(_text('バックアップを取り込む', 'Import a backup')),
      subtitle: Text(switch ((busy, done)) {
        (true, null) => _text('ZIP を確認中…', 'Checking the ZIP…'),
        (true, final value?) => _text(
          '取り込み中… ${(value * 100).round()}%',
          'Importing… ${(value * 100).round()}%',
        ),
        _ => _text(
          'ダウンロードした ZIP を、今のデータとマージして戻す',
          'Merge a downloaded ZIP into your current data',
        ),
      }),
      enabled: !busy,
      onTap: busy ? null : _import,
    );
  }
}
