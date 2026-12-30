import 'dart:typed_data';

import '../../editor/fog_article.dart';
import 'fog_article_card.dart';
import 'fog_article_draft.dart';
import '../../providers/article_preview_provider.dart';

import '../../providers/d1_fogs_provider.dart';
import 'hosted_fog_images.dart';
import '../../providers/official_plugin_settings.dart';
import 'daily_note_actions.dart';
import 'package:fogdrop/editor/fog_references.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:fogdrop/editor/fog_draft_controller.dart';
import 'package:fogdrop/editor/stored_body.dart';
import 'package:fogdrop/ui/components/fog_capture_feedback.dart';
import 'package:fogdrop/ui/components/fog_composer_submit.dart';
import 'package:fogdrop/editor/fogdrop_editor.dart';
import 'package:fogdrop/models/fog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fogdrop/providers/fogs_provider.dart';

class MobileComposerSheet extends ConsumerStatefulWidget {
  final Fog? fog;
  final int? expectedRevision;
  final FogArticle? sharedArticle;

  /// Text shared from another app; it becomes the draft body as is.
  final String? sharedText;
  const MobileComposerSheet({
    super.key,
    this.fog,
    this.expectedRevision,
    this.sharedArticle,
    this.sharedText,
  });

  @override
  ConsumerState<MobileComposerSheet> createState() =>
      _MobileComposerSheetState();
}

class _MobileComposerSheetState extends ConsumerState<MobileComposerSheet> {
  late final _initial = FogArticleMarkdown.split(
    widget.fog == null ? '' : StoredBody.text(widget.fog!.content),
  );
  late final _body = FogDraftController(
    text:
        widget.sharedText ??
        widget.sharedArticle?.url.toString() ??
        _initial.body,
  );
  late final _articleDraft = FogArticleDraft(
    body: _body,
    onChanged: () {
      if (mounted && !_isPosting) setState(() {});
    },
    enrich: (article) async =>
        await ref.read(articlePreviewProvider)?.enrich(article) ?? article,
  );
  FogArticle? get _article => _articleDraft.article;

  Future<void> _editHeadline() async {
    final value = _article;
    if (value == null) return;
    final updated = await editFogArticleTitle(context, value);
    if (updated != null &&
        mounted &&
        !_isPosting &&
        _article?.url == value.url) {
      _articleDraft.editTitle(updated);
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.fog case final fog?
        when widget.sharedText == null && widget.sharedArticle == null) {
      _body.load(fog.content);
    }
    _articleDraft.reset(
      _body.text,
      saved: _initial.article,
      shared: widget.sharedArticle,
    );
  }

  bool _isPosting = false;
  bool _pickingImages = false;
  List<Uint8List> _hostedImages = const [];

  Future<void> _pickHostedImages() async {
    if (_pickingImages || _isPosting) return;
    setState(() {
      _pickingImages = true;
      _saveError = null;
    });
    try {
      final images = await pickHostedFogImages(_hostedImages);
      if (mounted) setState(() => _hostedImages = images);
    } catch (error) {
      if (mounted) setState(() => _saveError = error);
    } finally {
      if (mounted) setState(() => _pickingImages = false);
    }
  }

  void _removeHostedImage(int index) {
    setState(() => _hostedImages = [..._hostedImages]..removeAt(index));
  }

  bool _askingToClose = false;
  Object? _saveError;

  @override
  void dispose() {
    _articleDraft.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _close() async {
    if (_isPosting || _pickingImages || _askingToClose) return;
    if (_body.text == _initial.body &&
        _articleDraft.unchangedFrom(_initial.article) &&
        _hostedImages.isEmpty) {
      Navigator.of(context).pop();
      return;
    }
    _askingToClose = true;
    final l10n = captureStrings(context);
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.discardFogTitle),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.discardFog),
          ),
        ],
      ),
    );
    _askingToClose = false;
    if (mounted && discard == true) Navigator.of(context).pop();
  }

  Future<void> _handlePost() async {
    if (_isPosting ||
        _pickingImages ||
        (_body.text.trim().isEmpty &&
            _article == null &&
            _hostedImages.isEmpty &&
            (widget.fog?.imageAttachmentIds.isEmpty ?? true))) {
      return;
    }
    final content = _body.storedBody(article: _article);
    final fog = widget.fog;
    final tags = FogReferences.values(
      _body.text,
      FogReferenceKind.tag,
    ).toList();
    setState(() {
      _isPosting = true;
      _saveError = null;
    });

    try {
      if (fog != null) {
        await ref
            .read(fogsProvider.notifier)
            .editFog(
              fog.id,
              content,
              tags: tags,
              locationJson: fog.locationJson,
              expectedRevision: widget.expectedRevision,
            );
      } else if (_hostedImages.isNotEmpty) {
        await (ref.read(fogsProvider.notifier) as D1Fogs).addFogWithImages(
          content,
          tags: tags,
          images: _hostedImages,
        );
      } else {
        await ref.read(fogsProvider.notifier).addFog(content, tags: tags);
      }
      if (mounted) {
        if (fog == null) revealLatestFog(ref);
        // true tells the opener the Fog was saved (a share returns to its app).
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _saveError = e);
      }
    } finally {
      if (mounted) setState(() => _isPosting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final bottomInset = media.viewInsets.bottom;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final l10n = captureStrings(context);
    final hosted = ref.watch(fogsProvider.notifier) is D1Fogs;

    final submit = ValueListenableBuilder<TextEditingValue>(
      valueListenable: _body,
      builder: (context, draft, _) {
        final canPost =
            draft.text.trim().isNotEmpty ||
            _article != null ||
            _hostedImages.isNotEmpty ||
            (widget.fog?.imageAttachmentIds.isNotEmpty ?? false);
        return FogComposerSubmit(
          buttonKey: const ValueKey('mobile-fog-submit'),
          onPressed: _isPosting || _pickingImages || !canPost
              ? null
              : _handlePost,
          posting: _isPosting,
          label: widget.fog == null ? l10n.postFog : l10n.saveFogEdit,
        );
      },
    );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Container(
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerLow,
          border: Border.all(color: colorScheme.outlineVariant),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        ),
        padding: EdgeInsets.only(
          top: 6,
          left: 8,
          right: 8,
          bottom:
              8 + (bottomInset > 0 ? bottomInset : media.viewPadding.bottom),
        ),
        // Super Editor owns vertical scrolling; the outer sheet only sizes it.
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: Text(
                    widget.fog == null ? l10n.fogComposerTitle : l10n.editFog,
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                IconButton(
                  icon: Icon(
                    Icons.close,
                    color: colorScheme.onSurface.withAlpha(140),
                  ),
                  tooltip: l10n.cancel,
                  onPressed: _isPosting ? null : _close,
                ),
              ],
            ),
            Flexible(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: media.size.height * 0.5),
                child: FogdropEditor(
                  dailyNoteActions: ref.watch(dailyNotesEnabledProvider)
                      ? DailyNoteEditorActions(
                          pickDate: () => pickDailyNoteDate(context),
                        )
                      : null,
                  controller: _body,
                  enabled: !_isPosting,
                  onSubmitShortcut: _handlePost,
                  // The sheet stays under the opened Drop, so the draft is
                  // still here when the writer comes back.
                  onOpenLink: (title) => openDropReference(context, ref, title),
                  // Start the delta IME on a tap after the Web modal is mounted.
                  autofocus: !kIsWeb,
                  compact: true,
                  growWithContent: true,
                  captureChrome: FogCaptureChrome(
                    hint: l10n.fogDraftHint,
                    submit: submit,
                    leading: hosted && widget.fog == null
                        ? IconButton(
                            icon: const Icon(Icons.image_outlined, size: 18),
                            onPressed: _isPosting || _pickingImages
                                ? null
                                : _pickHostedImages,
                            tooltip: l10n.attachFogImage,
                          )
                        : null,
                    feedback: _saveError != null
                        ? Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: FogSaveFeedback(error: _saveError!),
                          )
                        : null,
                  ),
                ),
              ),
            ),
            if (_article case final article?)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: FogArticleCard(
                  article: article,
                  draft: true,
                  onEdit: _isPosting ? null : _editHeadline,
                  onRemove: _isPosting ? null : _articleDraft.dismiss,
                ),
              ),
            if (_hostedImages.isNotEmpty)
              FogImageDraftPreviews(
                images: _hostedImages,
                onRemove: _isPosting || _pickingImages
                    ? null
                    : _removeHostedImage,
              ),
          ],
        ),
      ),
    );
  }
}
