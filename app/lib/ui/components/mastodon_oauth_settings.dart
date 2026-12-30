import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../providers/mastodon_oauth_provider.dart';
import '../../providers/native_device_ui_provider.dart';
import 'settings_section.dart';

class MastodonOAuthSettings extends ConsumerStatefulWidget {
  const MastodonOAuthSettings({super.key});

  @override
  ConsumerState<MastodonOAuthSettings> createState() =>
      _MastodonOAuthSettingsState();
}

class _MastodonOAuthSettingsState extends ConsumerState<MastodonOAuthSettings>
    with WidgetsBindingObserver {
  bool _checkingAfterBrowser = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _checkingAfterBrowser) {
      _checkingAfterBrowser = false;
      ref.read(mastodonOAuthProvider.notifier).refresh(force: true);
    }
  }

  bool _busy = false;

  String _label(String ja, String en) =>
      Localizations.localeOf(context).languageCode == 'ja' ? ja : en;

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (_) {
      if (mounted) {
        _message(
          'Mastodon連携を完了できませんでした。',
          'Could not complete the Mastodon connection.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _message(String ja, String en) => ScaffoldMessenger.maybeOf(
    context,
  )?.showSnackBar(SnackBar(content: Text(_label(ja, en))));

  @override
  Widget build(BuildContext context) {
    final paired = ref.watch(nativeDeviceUiProvider) != null;
    final data = ref.watch(mastodonOAuthProvider).value;
    if (data?.settings.available != true) return const SizedBox.shrink();
    final connected = data!.settings.account;
    final archived = data.settings.archiveAccount;
    final archiveOnly = connected == null && archived != null;
    final issuer = data.settings.origin?.host ?? 'Mastodon';
    final source = ref.read(mastodonOAuthProvider.notifier);
    return Column(
      children: [
        if (archiveOnly)
          ListTile(
            leading: const Icon(Icons.inventory_2_outlined),
            title: Text(
              data.failed && data.posts.isEmpty
                  ? _label('保存済み投稿を読み込めませんでした', 'Could not load saved posts')
                  : data.posts.isEmpty
                  ? _label('保存済み投稿はまだありません', 'No saved posts yet')
                  : _label('保存済みの投稿を表示中', 'Showing saved posts'),
            ),
            subtitle: Text(
              _label(
                '${archived.handle} · 連携していないため、新しい投稿は取得しません。',
                '${archived.handle} · Not connected, so new posts are not fetched.',
              ),
            ),
          ),
        ListTile(
          leading: const Icon(Icons.forum_outlined),
          title: Text(_label('Mastodonと連携', 'Connect Mastodon')),
          subtitle: Text(
            connected == null
                ? Uri.base.queryParameters['mastodon_oauth'] == 'failed'
                      ? _label(
                          '認証に失敗しました。もう一度お試しください。',
                          'Authorization failed. Please try again.',
                        )
                      : _label(
                          '$issuer で一度認証すると、Webでもアプリでもフォロワー限定投稿まで読めます。',
                          'Authorize on $issuer once to read your followers-only posts on the Web and in the app.',
                        )
                : _label(
                    '${connected.handle} · 読み取り専用。フォロワー限定の投稿も含めてFogdropに保存します。',
                    '${connected.handle} · Read-only. Your posts, including followers-only ones, are saved to Fogdrop.',
                  ),
          ),
          enabled: !_busy,
          onTap: _busy || connected != null
              ? null
              : () => _run(() async {
                  if (paired) _checkingAfterBrowser = true;
                  if (!await launchUrl(
                    await source.authorizationUrl(),
                    mode: paired
                        ? LaunchMode.externalApplication
                        : LaunchMode.platformDefault,
                    webOnlyWindowName: '_self',
                  )) {
                    throw StateError('Unable to open OAuth authorization');
                  }
                }),
          trailing: connected == null
              ? const Icon(Icons.open_in_new)
              : const Icon(Icons.check),
        ),
        if (data.before != null)
          SettingsSubTile(
            title: Text(_label('古い保存済み投稿を表示', 'Show older archived posts')),
            trailing: const Icon(Icons.history),
            enabled: !_busy,
            onTap: () => _run(source.loadOlderArchived),
          ),
        if (connected != null) ...[
          SettingsSubTile(
            title: Text(
              _label('連携したアカウントの投稿を再取得', 'Refresh connected account'),
            ),
            trailing: const Icon(Icons.refresh),
            enabled: !_busy,
            onTap: () => _run(() => source.refresh(force: true)),
          ),
          SettingsSubTile(
            destructive: true,
            title: Text(_label('Mastodonの連携を解除', 'Disconnect Mastodon')),
            subtitle: data.failed
                ? Text(_label('投稿を取得できませんでした。', 'Could not read posts.'))
                : null,
            enabled: !_busy,
            onTap: () => _run(() async {
              if (!await source.disconnect() && mounted) {
                _message(
                  'Mastodon側の連携解除を確認できませんでした。Mastodonの設定でも確認してください。',
                  'Could not confirm revocation on Mastodon. Check authorized apps on Mastodon.',
                );
              }
            }),
          ),
        ],
      ],
    );
  }
}
