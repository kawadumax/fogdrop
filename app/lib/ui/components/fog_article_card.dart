import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../editor/fog_article.dart';
import '../../providers/article_preview_provider.dart';
import '../../repositories/article_preview_repository.dart';
import '../../theme/design_tokens.dart';
import 'fog_capture_feedback.dart';

String _label(BuildContext context, String ja, String en, String zh) =>
    switch (Localizations.localeOf(context).languageCode) {
      'ja' => ja,
      'zh' => zh,
      _ => en,
    };

Future<FogArticle?> editFogArticleTitle(
  BuildContext context,
  FogArticle current,
) => showDialog<FogArticle>(
  context: context,
  builder: (_) => _HeadlineDialog(article: current),
);

class _HeadlineDialog extends StatefulWidget {
  const _HeadlineDialog({required this.article});
  final FogArticle article;

  @override
  State<_HeadlineDialog> createState() => _HeadlineDialogState();
}

class _HeadlineDialogState extends State<_HeadlineDialog> {
  late final _title = TextEditingController(text: widget.article.title);

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  void _submit() {
    Navigator.of(context).pop(widget.article.withTitle(_title.text));
  }

  @override
  Widget build(BuildContext context) {
    final strings = captureStrings(context);
    return AlertDialog(
      title: Text(_label(context, '記事の見出し', 'Article headline', '文章标题')),
      content: TextField(
        controller: _title,
        autofocus: true,
        decoration: InputDecoration(
          labelText: _label(
            context,
            '見出し（任意）',
            'Headline (optional)',
            '标题（可选）',
          ),
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(strings.cancel),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(_label(context, '適用', 'Apply', '应用')),
        ),
      ],
    );
  }
}

class FogArticleCard extends ConsumerWidget {
  const FogArticleCard({
    super.key,
    required this.article,
    this.draft = false,
    this.onRemove,
    this.onEdit,
  });
  final FogArticle article;
  final bool draft;
  final VoidCallback? onRemove;
  final VoidCallback? onEdit;

  /// The publisher's name (or the host), and the date when the page has one.
  String get _source {
    final name = article.siteName ?? article.url.host;
    final published = article.published?.toLocal();
    if (published == null) return name;
    return '$name · ${published.year}/${published.month}/${published.day}';
  }

  Future<void> _open(BuildContext context) async {
    try {
      if (await launchUrl(article.url, webOnlyWindowName: '_blank')) return;
    } on Exception {
      // Keep the original card if the platform can't open its URL.
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          _label(context, 'リンクを開けませんでした', 'Could not open the link', '无法打开链接'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preview = ref.watch(articlePreviewProvider);
    final colors = context.appColors;
    final scheme = Theme.of(context).colorScheme;
    final headline = Text(
      article.title ?? article.url.toString(),
      style: AppText.body.copyWith(
        color: colors.link,
        fontWeight: AppWeight.medium,
      ),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
    final secondary = AppText.caption.copyWith(color: colors.textSecondary);
    final source = Text(
      _source,
      style: secondary,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    final description = switch (article.description) {
      final text? => Text(
        text,
        style: secondary,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      null => null,
    };
    if (draft) {
      return Card(
        key: const ValueKey('fog-article-card'),
        margin: const EdgeInsets.symmetric(vertical: AppSpace.xs),
        color: scheme.surfaceContainerHighest,
        elevation: 0,
        child: ListTile(
          dense: true,
          leading: _ArticleImage(
            source: article.thumbnail,
            preview: preview,
            large: false,
          ),
          title: headline,
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              source,
              if (description != null)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpace.xs),
                  child: description,
                ),
            ],
          ),
          onTap: onEdit,
          trailing: IconButton(
            tooltip: _label(
              context,
              '記事リンクを外す',
              'Remove article link',
              '移除文章链接',
            ),
            icon: const Icon(Icons.close, size: 18),
            onPressed: onRemove,
          ),
        ),
      );
    }
    return Card(
      key: const ValueKey('fog-article-card'),
      margin: const EdgeInsets.symmetric(vertical: AppSpace.xs),
      color: scheme.surfaceContainerHighest,
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.cardAll),
      child: InkWell(
        onTap: () => _open(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            _ArticleImage(
              source: article.thumbnail,
              preview: preview,
              large: true,
            ),
            Padding(
              padding: const EdgeInsets.all(AppSpace.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(child: source),
                      const SizedBox(width: AppSpace.sm),
                      Icon(
                        Icons.open_in_new,
                        size: 16,
                        color: colors.textSecondary,
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpace.xxs),
                  headline,
                  if (description != null) ...[
                    const SizedBox(height: AppSpace.xxs),
                    description,
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The article's image, loaded through the Fogdrop server. In the reading
/// card it spans the top and disappears if the image can't be shown; in the
/// draft it is a small square with an icon in its place.
class _ArticleImage extends StatefulWidget {
  const _ArticleImage({
    required this.source,
    required this.preview,
    required this.large,
  });
  final Uri? source;
  final ArticlePreviewRepository? preview;
  final bool large;

  @override
  State<_ArticleImage> createState() => _ArticleImageState();
}

class _ArticleImageState extends State<_ArticleImage> {
  Future<Uint8List>? _bytes;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(_ArticleImage old) {
    super.didUpdateWidget(old);
    if (old.source != widget.source || old.preview != widget.preview) _load();
  }

  void _load() {
    final source = widget.source;
    final preview = widget.preview;
    _bytes = source == null || preview == null || !preview.available
        ? null
        : preview.thumbnail(source);
  }

  Widget _missing() => widget.large
      ? const SizedBox.shrink()
      : const SizedBox.square(
          dimension: AppLinkCard.draftThumbnail,
          child: Icon(Icons.article_outlined, size: 20),
        );

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    if (bytes == null) return _missing();
    return FutureBuilder<Uint8List>(
      future: bytes,
      builder: (context, snapshot) {
        final data = snapshot.data;
        if (snapshot.hasError || (data != null && data.isEmpty)) {
          return _missing();
        }
        final Widget image = data == null
            // Keep the image's place while it loads, so the card does not
            // grow under the reader's finger.
            ? ColoredBox(color: context.appColors.codeBackground)
            : Image.memory(
                data,
                fit: BoxFit.cover,
                excludeFromSemantics: true,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => _missing(),
              );
        if (widget.large) {
          return AspectRatio(
            aspectRatio: AppLinkCard.imageAspectRatio,
            child: image,
          );
        }
        return ClipRRect(
          borderRadius: AppRadius.cardAll,
          child: SizedBox.square(
            dimension: AppLinkCard.draftThumbnail,
            child: image,
          ),
        );
      },
    );
  }
}
