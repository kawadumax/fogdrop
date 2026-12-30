import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../l10n/app_localizations.dart';
import '../../providers/mastodon_oauth_provider.dart';
import '../../providers/mastodon_source_provider.dart';
import 'mastodon_oauth_settings.dart';
import '../../repositories/mastodon_oauth_repository.dart';
import '../../repositories/mastodon_public_repository.dart';
import '../../theme/design_tokens.dart';
import 'card_copy.dart';
import 'settings_section.dart';
import 'timeline_card.dart';

String _text(BuildContext context, String ja, String en) =>
    Localizations.localeOf(context).languageCode == 'ja' ? ja : en;

class MastodonPluginSettings extends ConsumerWidget {
  const MastodonPluginSettings({super.key});

  Future<void> _configure(
    BuildContext context,
    WidgetRef ref,
    MastodonAccount? current,
  ) async {
    final account = await showDialog<MastodonAccount>(
      context: context,
      builder: (_) => _MastodonAccountDialog(initial: current?.handle ?? ''),
    );
    if (account == null || !context.mounted) return;
    try {
      await ref.read(mastodonSourceProvider.notifier).configure(account);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _text(
                context,
                'アカウントの設定を保存できませんでした。',
                'Could not save the account.',
              ),
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final source = ref.watch(mastodonSourceProvider).asData?.value;
    final controller = ref.read(mastodonSourceProvider.notifier);
    return Column(
      children: [
        const MastodonOAuthSettings(),
        if (!ref.watch(mastodonWorkerConnectionProvider)) ...[
          ListTile(
            leading: const Icon(Icons.forum_outlined),
            title: const Text('Mastodon'),
            subtitle: Text(
              source?.account?.handle ??
                  _text(
                    context,
                    '自分の公開投稿を表示します。この端末のみ。',
                    'Show your public posts on this device.',
                  ),
            ),
            trailing: Switch(
              value: source?.enabled == true,
              onChanged: source == null
                  ? null
                  : (value) async {
                      try {
                        if (!value) {
                          await controller.disable();
                        } else if (source.account case final account?) {
                          await controller.configure(account);
                        } else {
                          await _configure(context, ref, null);
                        }
                      } catch (_) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                _text(
                                  context,
                                  '設定を保存できませんでした。',
                                  'Could not save the setting.',
                                ),
                              ),
                            ),
                          );
                        }
                      }
                    },
            ),
            onTap: source == null
                ? null
                : () => _configure(context, ref, source.account),
          ),
          if (source?.enabled == true)
            SettingsSubTile(
              title: Text(_text(context, '投稿を再取得', 'Refresh posts')),
              subtitle: source!.failed
                  ? Text(
                      _text(
                        context,
                        '取得できませんでした。アカウント名やサーバーの公開 API を確認してください。',
                        'Could not read posts. Check the handle and the server’s public API.',
                      ),
                    )
                  : null,
              trailing: source.refreshing
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh),
              onTap: source.refreshing
                  ? null
                  : () => controller.refresh(force: true),
            ),
        ],
      ],
    );
  }
}

class _MastodonAccountDialog extends StatefulWidget {
  const _MastodonAccountDialog({required this.initial});
  final String initial;
  @override
  State<_MastodonAccountDialog> createState() => _MastodonAccountDialogState();
}

class _MastodonAccountDialogState extends State<_MastodonAccountDialog> {
  late final _handle = TextEditingController(text: widget.initial);
  bool _invalid = false;

  void _submit() {
    final account = MastodonAccount.parse(_handle.text);
    if (account == null) {
      setState(() => _invalid = true);
    } else {
      Navigator.pop(context, account);
    }
  }

  @override
  void dispose() {
    _handle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(_text(context, 'Mastodon の公開投稿', 'Public Mastodon posts')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _text(
                context,
                '自分のアカウント名を入力してください。公開投稿だけを取得します。パスワードは不要です。',
                'Enter your own account handle. Only public posts are fetched. No password needed.',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _handle,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                hintText: '@yourname@mastodon.social',
                errorText: !_invalid
                    ? null
                    : _text(
                        context,
                        '@ユーザー名@サーバー名 の形式で入力してください。',
                        'Enter a handle as @name@server.',
                      ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(_text(context, 'オンにして取得', 'Enable and fetch')),
        ),
      ],
    );
  }
}

/// The account name without its server, for a Timeline card header:
/// `@alice@mastodon.social` becomes `@alice`.
String mastodonShortHandle(String handle) {
  final name = handle.startsWith('@') ? handle.substring(1) : handle;
  final at = name.indexOf('@');
  return '@${at < 0 ? name : name.substring(0, at)}';
}

class MastodonSourceCard extends ConsumerWidget {
  const MastodonSourceCard({
    super.key,
    required this.post,
    required this.handle,
    this.allowRefresh = true,
    this.useOAuthRefresh = false,
    this.archived = false,
    this.useTimelineHeader = false,
  });
  final MastodonPost post;
  final String handle;
  final bool allowRefresh;
  final bool useOAuthRefresh;
  final bool archived;
  final bool useTimelineHeader;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final localTime = post.createdAt.toLocal();
    final time = MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(localTime),
      alwaysUse24HourFormat: true,
    );
    final secondary = context.appColors.textSecondary;
    final copyText = mastodonCardText(post);
    return TimelineCard(
      external: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TimelineCardHeader(
            time: useTimelineHeader ? localTime : null,
            icon: Icons.forum_outlined,
            label: 'Mastodon · ${mastodonShortHandle(handle)}',
            trailing: [
              if (!useTimelineHeader) ...[
                const SizedBox(width: AppSpace.sm),
                Text(time, style: AppText.caption.copyWith(color: secondary)),
              ],
              if (post.followersOnly)
                Tooltip(
                  message: _text(context, 'フォロワー限定', 'Followers only'),
                  child: Icon(
                    Icons.lock_outline,
                    size: timelineCardSourceIconSize,
                    color: secondary,
                  ),
                ),
              if (allowRefresh ||
                  archived ||
                  post.url != null ||
                  copyText != null)
                TimelineCardMenuButton<_PostAction>(
                  tooltip: _text(context, '投稿メニュー', 'Post menu'),
                  onSelected: (action) async {
                    if (action == _PostAction.copyText) {
                      if (copyText != null) {
                        await copyCardText(context, copyText);
                      }
                      return;
                    }
                    if (action == _PostAction.copyLink) {
                      if (post.url case final url?) {
                        await copyCardText(context, url.toString());
                      }
                      return;
                    }
                    if (action == _PostAction.removeArchived) {
                      final approved = await showDialog<bool>(
                        context: context,
                        builder: (dialog) => AlertDialog(
                          title: Text(
                            _text(context, '保存した投稿を削除？', 'Remove saved post?'),
                          ),
                          content: Text(
                            _text(
                              context,
                              'Fogdropの保存分だけ削除します。この投稿は再取り込みされません。',
                              'Only the Fogdrop copy is removed. This post will not be imported again.',
                            ),
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(dialog, false),
                              child: Text(_text(context, 'キャンセル', 'Cancel')),
                            ),
                            TextButton(
                              onPressed: () => Navigator.pop(dialog, true),
                              child: Text(_text(context, '削除', 'Remove')),
                            ),
                          ],
                        ),
                      );
                      if (approved != true || !context.mounted) return;
                      try {
                        await ref
                            .read(mastodonOAuthProvider.notifier)
                            .removeArchived(post.id);
                      } catch (_) {
                        if (context.mounted) {
                          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                            SnackBar(
                              content: Text(
                                _text(
                                  context,
                                  '削除できませんでした。',
                                  'Could not remove the saved post.',
                                ),
                              ),
                            ),
                          );
                        }
                      }
                      return;
                    }
                    if (action == _PostAction.original) {
                      if (post.url case final url?) {
                        await launchUrl(
                          url,
                          mode: LaunchMode.externalApplication,
                        );
                      }
                      return;
                    }
                    final MastodonPostRefresh result;
                    try {
                      result = useOAuthRefresh
                          ? await ref
                                .read(mastodonOAuthProvider.notifier)
                                .refreshPost(post.id)
                          : await ref
                                .read(mastodonSourceProvider.notifier)
                                .refreshPost(post.id);
                    } on MastodonOAuthException catch (error) {
                      if (!context.mounted) return;
                      final message = error.statusCode == 409
                          ? _text(
                              context,
                              '再取得するにはアーカイブを再開してください',
                              'Resume the archive to refresh this post',
                            )
                          : _text(
                              context,
                              '再取得するにはMastodonを再連携してください',
                              'Reconnect Mastodon to refresh this post',
                            );
                      ScaffoldMessenger.maybeOf(
                        context,
                      )?.showSnackBar(SnackBar(content: Text(message)));
                      return;
                    }
                    if (!context.mounted) return;
                    final message = switch (result) {
                      MastodonPostRefresh.updated => _text(
                        context,
                        '投稿を更新しました',
                        'Post refreshed',
                      ),
                      MastodonPostRefresh.unavailable => _text(
                        context,
                        '元の投稿を取得できません',
                        'The original post is unavailable',
                      ),
                      MastodonPostRefresh.failed => _text(
                        context,
                        '再取得に失敗しました',
                        'Could not refresh the post',
                      ),
                      MastodonPostRefresh.busy => _text(
                        context,
                        '少し待ってからもう一度お試しください',
                        'Try again in a moment',
                      ),
                    };
                    ScaffoldMessenger.maybeOf(
                      context,
                    )?.showSnackBar(SnackBar(content: Text(message)));
                  },
                  itemBuilder: (_) => [
                    if (copyText != null)
                      PopupMenuItem(
                        value: _PostAction.copyText,
                        child: Text(AppLocalizations.of(context)!.cardCopyText),
                      ),
                    if (post.url != null)
                      PopupMenuItem(
                        value: _PostAction.copyLink,
                        child: Text(AppLocalizations.of(context)!.cardCopyLink),
                      ),
                    if (archived)
                      PopupMenuItem(
                        value: _PostAction.removeArchived,
                        child: Text(
                          _text(context, 'Fogdropの保存分を削除', 'Remove saved copy'),
                        ),
                      ),
                    if (allowRefresh)
                      PopupMenuItem(
                        value: _PostAction.refresh,
                        child: Text(
                          _text(context, 'この投稿を再取得', 'Refresh this post'),
                        ),
                      ),
                    if (post.url != null)
                      PopupMenuItem(
                        value: _PostAction.original,
                        child: Text(
                          _text(context, '元の投稿を開く', 'Open original post'),
                        ),
                      ),
                  ],
                ),
            ],
          ),
          _MastodonPostContent(
            key: ValueKey((
              handle,
              post.id,
              post.warning,
              post.sensitive,
              post.images
                  .map((image) => image.previewUrl.toString())
                  .join('\n'),
            )),
            post: post,
          ),
        ],
      ),
    );
  }
}

enum _PostAction { copyText, copyLink, refresh, original, removeArchived }

class _MastodonPostContent extends ConsumerStatefulWidget {
  const _MastodonPostContent({super.key, required this.post});
  final MastodonPost post;

  @override
  ConsumerState<_MastodonPostContent> createState() =>
      _MastodonPostContentState();
}

class _MastodonPostContentState extends ConsumerState<_MastodonPostContent> {
  bool _expanded = false;
  List<Future<Uint8List?>>? _images;

  @override
  void didUpdateWidget(covariant _MastodonPostContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previous = oldWidget.post;
    final current = widget.post;
    final oldImages = previous.images;
    final newImages = current.images;
    final sameImages =
        oldImages.length == newImages.length &&
        Iterable<int>.generate(oldImages.length).every((index) {
          final oldImage = oldImages[index];
          final newImage = newImages[index];
          return oldImage.previewUrl == newImage.previewUrl &&
              oldImage.oauthProxy == newImage.oauthProxy;
        });
    if (previous.id != current.id ||
        previous.archived != current.archived ||
        previous.sensitive != current.sensitive ||
        previous.warning != current.warning) {
      _expanded = false;
      _images = null;
    } else if (!sameImages) {
      _images = null;
    }
  }

  Future<Uint8List?> _loadImage(MastodonImage image) async {
    try {
      if (image.oauthProxy) {
        return await ref
            .read(mastodonOAuthRepositoryProvider)
            ?.loadImage(image);
      }
      return await ref.read(mastodonRepositoryProvider).loadImage(image);
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final post = widget.post;
    final warning = post.warning;
    final images = _images;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (warning != null) ...[
          Text(warning),
          TextButton(
            onPressed: () => setState(() {
              _expanded = !_expanded;
              if (!_expanded) _images = null;
            }),
            child: Text(
              _expanded
                  ? _text(context, '本文を隠す', 'Hide content')
                  : _text(context, '本文を表示', 'Show content'),
            ),
          ),
        ],
        if (warning == null || _expanded) ...[
          if (post.text.isNotEmpty)
            Text(post.text)
          else if (post.images.isEmpty)
            Text(_text(context, '添付のある投稿', 'Post with attachments')),
          if (post.archived && post.hasAttachments && post.images.isEmpty)
            Text(_text(context, '保存済みの画像はありません', 'No image preview was saved')),
          if (post.images.isNotEmpty) ...[
            TextButton.icon(
              icon: const Icon(Icons.image_outlined),
              onPressed: () => setState(() {
                _images = images == null
                    ? post.images.map(_loadImage).toList()
                    : null;
              }),
              label: Text(
                images != null
                    ? _text(context, '画像を隠す', 'Hide images')
                    : post.sensitive
                    ? _text(context, 'センシティブな画像を表示', 'Show sensitive images')
                    : _text(context, '画像を表示', 'Show images'),
              ),
            ),
            if (images != null)
              for (var i = 0; i < images.length; i++)
                _MastodonImagePreview(
                  bytes: images[i],
                  label:
                      post.images[i].description ??
                      _text(context, 'Mastodonの添付画像', 'Mastodon attachment'),
                ),
          ],
        ],
      ],
    );
  }
}

class _MastodonImagePreview extends StatelessWidget {
  const _MastodonImagePreview({required this.bytes, required this.label});
  final Future<Uint8List?> bytes;
  final String label;

  @override
  Widget build(BuildContext context) {
    Widget unavailable() => Text(
      _text(
        context,
        '画像を表示できません。元の投稿で確認できます。',
        'Image unavailable. View it in the original post.',
      ),
    );
    return FutureBuilder<Uint8List?>(
      future: bytes,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Padding(
            padding: EdgeInsets.all(AppSpace.sm),
            child: CircularProgressIndicator(),
          );
        }
        final data = snapshot.data;
        if (data == null || data.isEmpty) return unavailable();
        return Padding(
          padding: const EdgeInsets.only(top: AppSpace.sm, bottom: AppSpace.xs),
          child: ClipRRect(
            borderRadius: AppRadius.cardAll,
            child: Image.memory(
              data,
              semanticLabel: label,
              height: 240,
              fit: BoxFit.scaleDown,
              errorBuilder: (_, _, _) => unavailable(),
            ),
          ),
        );
      },
    );
  }
}
