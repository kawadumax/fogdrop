import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../providers/ingest_provider.dart';
import '../../repositories/fog_api_exception.dart';
import '../../repositories/ingest_repository.dart';
import '../../theme/design_tokens.dart';
import 'settings_section.dart';

/// API tokens that let outside tools post Fogs: the active tokens with their
/// source and when each was last used, and issuing a new token, whose secret
/// is shown only once. The settings page puts this under its own heading.
class IngestSettings extends ConsumerStatefulWidget {
  const IngestSettings({super.key});

  @override
  ConsumerState<IngestSettings> createState() => _IngestSettingsState();
}

class _IngestSettingsState extends ConsumerState<IngestSettings> {
  bool _busy = false;

  bool get _ja => Localizations.localeOf(context).languageCode == 'ja';
  String _t(String ja, String en) => _ja ? ja : en;

  void _notice(String text) => ScaffoldMessenger.maybeOf(
    context,
  )?.showSnackBar(SnackBar(content: Text(text)));

  Future<void> _run(Future<void> Function(IngestRepository) action) async {
    final repository = ref.read(ingestRepositoryProvider);
    if (_busy || repository == null) return;
    setState(() => _busy = true);
    try {
      await action(repository);
    } on FogApiException catch (error) {
      if (mounted) {
        _notice(switch (error.code) {
          'token_limit' => _t(
            '発行できるトークンは10個までです。使っていないものを取り消してください。',
            'You can have up to 10 tokens. Revoke one you no longer use.',
          ),
          'invalid_field' => _t(
            '名前とソースを確かめてください。',
            'Check the name and the source.',
          ),
          _ => _t('保存できませんでした。もう一度お試しください。', 'Could not save. Please retry.'),
        });
      }
    } catch (_) {
      if (mounted) {
        _notice(_t('保存できませんでした。もう一度お試しください。', 'Could not save. Please retry.'));
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        ref.invalidate(ingestOverviewProvider);
      }
    }
  }

  String _when(DateTime? time) {
    if (time == null) return _t('まだ使われていません', 'Not used yet');
    final local = time.toLocal();
    final date = MaterialLocalizations.of(context).formatMediumDate(local);
    final clock = MaterialLocalizations.of(
      context,
    ).formatTimeOfDay(TimeOfDay.fromDateTime(local));
    return _t('最後に使用: $date $clock', 'Last used: $date $clock');
  }

  Future<void> _issue(IngestOverview overview) async {
    final request = await showDialog<({String label, String source})>(
      context: context,
      builder: (_) => _IssueDialog(
        ja: _ja,
        suggestedSource: overview.sources.isEmpty
            ? 'ai'
            : overview.sources.first.slug,
      ),
    );
    if (request == null || !mounted) return;
    IssuedIngestToken? issued;
    Uri? postUrl;
    await _run((repository) async {
      postUrl = repository.postUrl;
      issued = await repository.issue(
        label: request.label,
        source: request.source,
      );
    });
    final token = issued;
    if (token == null || postUrl == null || !mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _IssuedDialog(ja: _ja, token: token, postUrl: postUrl!),
    );
  }

  Future<void> _revoke(IngestToken token) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          _t('「${token.label}」を取り消しますか？', 'Revoke “${token.label}”?'),
        ),
        content: Text(
          _t(
            'このトークンでは投稿できなくなります。これまでの投稿は残ります。',
            'Posts with this token will stop. Earlier posts stay.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(AppLocalizations.of(context)!.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(_t('取り消す', 'Revoke')),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _run((repository) => repository.revoke(token.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(ingestRepositoryProvider) == null) {
      return const SizedBox.shrink();
    }
    final status = ref.watch(ingestOverviewProvider);
    final theme = Theme.of(context);
    final overview = status.asData?.value;
    final header = ListTile(
      key: const ValueKey('ingest-settings'),
      leading: const Icon(Icons.vpn_key_outlined),
      title: Text(_t('APIトークン', 'API tokens')),
      subtitle: Text(
        _t(
          '外部ツールから Fog を投稿するためのトークン',
          'Tokens for posting Fogs from outside tools',
        ),
      ),
      trailing: status.hasError
          ? IconButton(
              tooltip: MaterialLocalizations.of(
                context,
              ).refreshIndicatorSemanticLabel,
              icon: const Icon(Icons.refresh),
              onPressed: () => ref.invalidate(ingestOverviewProvider),
            )
          : null,
    );
    if (status.hasError) {
      return Column(
        children: [
          header,
          ListTile(
            dense: true,
            title: Text(_t('読み込めませんでした', 'Could not load')),
          ),
        ],
      );
    }
    if (overview == null) {
      return Column(
        children: [header, const LinearProgressIndicator(minHeight: 2)],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        for (final token in overview.tokens)
          SettingsSubTile(
            key: ValueKey('ingest-token-${token.id}'),
            title: Text(token.label),
            subtitle: Text(
              [
                _t('ソース: ${token.source.slug}', 'Source: ${token.source.slug}'),
                if (!token.source.enabled) _t('停止中', 'Paused'),
                _when(token.lastUsedAt),
              ].join(' · '),
              style: theme.textTheme.bodySmall,
            ),
            trailing: IconButton(
              tooltip: _t('取り消す', 'Revoke'),
              icon: const Icon(Icons.delete_outline),
              onPressed: _busy ? null : () => _revoke(token),
            ),
          ),
        SettingsSubTile(
          key: const ValueKey('ingest-issue'),
          title: Text(
            _t('トークンを発行', 'Issue a token'),
            style: TextStyle(color: context.appColors.link),
          ),
          trailing: Icon(Icons.add, color: context.appColors.link),
          enabled: !_busy,
          onTap: _busy ? null : () => _issue(overview),
        ),
      ],
    );
  }
}

class _IssueDialog extends StatefulWidget {
  const _IssueDialog({required this.ja, required this.suggestedSource});

  final bool ja;
  final String suggestedSource;

  @override
  State<_IssueDialog> createState() => _IssueDialogState();
}

class _IssueDialogState extends State<_IssueDialog> {
  final _label = TextEditingController();
  late final _source = TextEditingController(text: widget.suggestedSource);

  String _t(String ja, String en) => widget.ja ? ja : en;

  bool get _valid =>
      _label.text.trim().isNotEmpty && validIngestSlug(_source.text.trim());

  @override
  void dispose() {
    _label.dispose();
    _source.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sourceText = _source.text.trim();
    return AlertDialog(
      title: Text(_t('トークンを発行', 'Issue a token')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const ValueKey('ingest-issue-label'),
              controller: _label,
              autofocus: true,
              maxLength: 40,
              decoration: InputDecoration(
                labelText: _t('名前', 'Name'),
                hintText: _t('例: 夜のまとめAI', 'e.g. Nightly summary'),
              ),
              onChanged: (_) => setState(() {}),
            ),
            TextField(
              key: const ValueKey('ingest-issue-source'),
              controller: _source,
              maxLength: 32,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: _t('ソース', 'Source'),
                helperText: _t(
                  '英小文字・数字・ハイフン',
                  'Lowercase letters, digits and hyphens',
                ),
                errorText: sourceText.isEmpty || validIngestSlug(sourceText)
                    ? null
                    : _t(
                        '使えない文字があります',
                        'Contains characters that are not allowed',
                      ),
              ),
              onChanged: (_) => setState(() {}),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(AppLocalizations.of(context)!.cancel),
        ),
        FilledButton(
          key: const ValueKey('ingest-issue-confirm'),
          onPressed: _valid
              ? () => Navigator.pop(context, (
                  label: _label.text.trim(),
                  source: _source.text.trim(),
                ))
              : null,
          child: Text(_t('発行', 'Issue')),
        ),
      ],
    );
  }
}

class _IssuedDialog extends StatelessWidget {
  const _IssuedDialog({
    required this.ja,
    required this.token,
    required this.postUrl,
  });

  final bool ja;
  final IssuedIngestToken token;
  final Uri postUrl;

  String _t(String ja, String en) => this.ja ? ja : en;

  Widget _copyable(BuildContext context, String label, String value, Key key) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: theme.textTheme.labelMedium),
        Row(
          children: [
            Expanded(
              child: SelectableText(value, key: key, style: AppText.code),
            ),
            IconButton(
              tooltip: _t('コピー', 'Copy'),
              icon: const Icon(Icons.copy),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: value));
                if (context.mounted) {
                  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                    SnackBar(content: Text(_t('コピーしました', 'Copied'))),
                  );
                }
              },
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(_t('トークンを発行しました', 'Token issued')),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_t('このトークンは今だけ表示されます。', 'This token is shown only now.')),
          const SizedBox(height: AppSpace.md),
          _copyable(
            context,
            _t('トークン', 'Token'),
            token.secret,
            const ValueKey('ingest-issued-token'),
          ),
          const SizedBox(height: AppSpace.sm),
          _copyable(
            context,
            _t('投稿先URL', 'Post URL'),
            postUrl.toString(),
            const ValueKey('ingest-issued-url'),
          ),
          const SizedBox(height: AppSpace.sm),
          Text(_t('ソース: ${token.source.slug}', 'Source: ${token.source.slug}')),
        ],
      ),
    ),
    actions: [
      FilledButton(
        key: const ValueKey('ingest-issued-close'),
        onPressed: () => Navigator.pop(context),
        child: Text(_t('閉じる', 'Close')),
      ),
    ],
  );
}
