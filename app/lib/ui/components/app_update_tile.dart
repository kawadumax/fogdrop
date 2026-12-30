import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/app_update_provider.dart';

/// Settings row for the in-app update of the paired Android app (#111).
class AppUpdateTile extends ConsumerStatefulWidget {
  const AppUpdateTile({super.key});

  @override
  ConsumerState<AppUpdateTile> createState() => _AppUpdateTileState();
}

enum _Phase { idle, checking, downloading }

class _AppUpdateTileState extends ConsumerState<AppUpdateTile> {
  _Phase phase = _Phase.idle;
  int? installed;
  UpdateCheck? result;
  double progress = 0;

  String _t(String ja, String en) =>
      Localizations.localeOf(context).languageCode == 'ja' ? ja : en;

  @override
  void initState() {
    super.initState();
    ref.read(appUpdaterProvider)?.installedVersion().then((code) {
      if (mounted) setState(() => installed = code);
    }, onError: (_) {});
  }

  void _show(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _check(AppUpdater updater) async {
    setState(() => phase = _Phase.checking);
    try {
      final found = await updater.check();
      if (mounted) setState(() => result = found);
    } catch (_) {
      if (mounted) {
        _show(_t('更新を確認できませんでした', 'Could not check for updates'));
      }
    } finally {
      if (mounted) setState(() => phase = _Phase.idle);
    }
  }

  Future<void> _install(AppUpdater updater, AvailableUpdate update) async {
    if (!await updater.canInstall()) {
      if (!mounted) return;
      final open = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(_t('インストールの許可', 'Allow installs')),
          content: Text(
            _t(
              '更新を入れるには、Android の設定で Fogdrop に「不明なアプリのインストール」を許可してください。許可したら、もう一度「入れる」を押してください。',
              'To install updates, allow Fogdrop to install unknown apps in Android settings, then tap Install again.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(_t('キャンセル', 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(_t('設定を開く', 'Open settings')),
            ),
          ],
        ),
      );
      if (open == true) await updater.openInstallPermission();
      return;
    }
    setState(() {
      phase = _Phase.downloading;
      progress = 0;
    });
    try {
      await updater.install(
        update,
        onProgress: (value) {
          if (mounted) setState(() => progress = value);
        },
      );
    } catch (_) {
      if (mounted) {
        _show(
          _t(
            'ダウンロードまたは確認に失敗しました。もう一度お試しください。',
            'The download or its check failed. Try again.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => phase = _Phase.idle);
    }
  }

  @override
  Widget build(BuildContext context) {
    final updater = ref.watch(appUpdaterProvider);
    if (updater == null) return const SizedBox.shrink();
    final current = installed == null
        ? null
        : _t('いまの版: $installed', 'Installed: $installed');
    final found = switch (result) {
      UpdateFound(:final update) => update,
      _ => null,
    };
    final String status = switch ((phase, result)) {
      (_Phase.checking, _) => _t('確認しています…', 'Checking…'),
      (_Phase.downloading, _) => _t(
        'ダウンロード中 ${(progress * 100).floor()}%',
        'Downloading ${(progress * 100).floor()}%',
      ),
      (_, UpdateFound(:final update)) => _t(
        '新しい版 ${update.versionName} があります（${_megabytes(update.size)}）',
        'Version ${update.versionName} is available (${_megabytes(update.size)})',
      ),
      (_, UpToDate()) => _t('最新の版です', 'You have the latest version'),
      (_, UpdatesOff()) => _t('更新の確認はオフです', 'Update checks are off'),
      (_, UpdatesNotConfigured()) => _t(
        '更新の確認先が設定されていません',
        'No update source is set up',
      ),
      _ => current ?? '',
    };
    final busy = phase != _Phase.idle;
    return ListTile(
      leading: const Icon(Icons.system_update_outlined),
      title: Text(_t('アップデート', 'App update')),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(status),
          if (result != null && current != null) Text(current),
          if (phase == _Phase.downloading)
            LinearProgressIndicator(value: progress),
        ],
      ),
      trailing: busy
          ? null
          : found != null
          ? FilledButton(
              onPressed: () => _install(updater, found),
              child: Text(_t('入れる', 'Install')),
            )
          : TextButton(
              onPressed: () => _check(updater),
              child: Text(_t('確認', 'Check')),
            ),
    );
  }

  static String _megabytes(int bytes) =>
      '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}
