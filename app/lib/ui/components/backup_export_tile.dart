import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../repositories/backup_repository.dart';
import 'backup_download_stub.dart'
    if (dart.library.js_interop) 'backup_download_web.dart';

final backupAvailableProvider = Provider<bool>((_) => false);

class BackupExportTile extends StatefulWidget {
  const BackupExportTile({super.key});

  @override
  State<BackupExportTile> createState() => _BackupExportTileState();
}

class _BackupExportTileState extends State<BackupExportTile> {
  bool busy = false;

  String _text(String ja, String en) =>
      Localizations.localeOf(context).languageCode == 'ja' ? ja : en;

  Future<void> _export() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(_text('バックアップをダウンロード', 'Download a backup')),
        content: Text(_text(
          'ZIPには本文（各FogのMarkdownファイルも）、画像、保存済みのMastodon投稿（鍵付きも含む）が入ります。暗号化されないので、安全な場所に保管してください。',
          'The ZIP contains notes (each Fog also as a Markdown file), images, and saved Mastodon posts, including followers-only posts. It is not encrypted. Keep it somewhere private.',
        )),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(_text('キャンセル', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(_text('ダウンロード', 'Download')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => busy = true);
    final backup = BackupRepository(Uri.parse(Uri.base.origin));
    try {
      final date = DateTime.now().toUtc();
      final Uint8List bytes = await backup.create(startedAt: date);
      if (!mounted) return;
      final stamp = date.toIso8601String().replaceAll(':', '').split('.').first;
      saveBackup(bytes, 'fogdrop-backup-$stamp.zip');
    } on BackupTooLarge {
      if (!mounted) return;
      _failure(_text(
        'バックアップがこのブラウザで扱える上限を超えています。ファイルは作成しませんでした。',
        'This backup exceeds the browser size limit. No file was created.',
      ));
    } catch (_) {
      if (!mounted) return;
      _failure(_text(
        'バックアップを作成できませんでした。再ログインや再読み込みの後でも失敗する場合は、時間をおいてお試しください。',
        'Could not create a complete backup. Sign in again or retry later.',
      ));
    } finally {
      backup.dispose();
      if (mounted) setState(() => busy = false);
    }
  }

  void _failure(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  @override
  Widget build(BuildContext context) => ListTile(
    leading: const Icon(Icons.file_download),
    title: Text(_text('データエクスポート', 'Export data')),
    subtitle: Text(busy
        ? _text('バックアップを作成中…', 'Preparing your backup…')
        : _text('本文・画像・保存済み投稿をZIPでダウンロード', 'Download notes, images and saved posts as a ZIP')),
    trailing: busy
        ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
        : null,
    enabled: !busy,
    onTap: busy ? null : _export,
  );
}
