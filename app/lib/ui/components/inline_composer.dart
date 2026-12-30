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
import 'package:fogdrop/editor/fog_draft_controller.dart';
import 'package:fogdrop/editor/stored_body.dart';
import 'package:fogdrop/ui/components/fog_capture_feedback.dart';
import 'package:fogdrop/ui/components/fog_card_from_timeline.dart'
    show fogTimelineLaneWidth, fogTimelineSideInset;
import 'package:fogdrop/ui/components/fog_composer_submit.dart';
import 'package:fogdrop/editor/fogdrop_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fogdrop/providers/fogs_provider.dart';
import 'package:fogdrop/models/fog.dart';
import 'package:fogdrop/providers/fog_edit_state_provider.dart';

class InlineComposer extends ConsumerStatefulWidget {
  const InlineComposer({super.key});

  @override
  ConsumerState<InlineComposer> createState() => _InlineComposerState();
}

class _InlineComposerState extends ConsumerState<InlineComposer> {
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

  Object? _saveError;
  final _body = FogDraftController();
  Fog? _editingFog;
  int? _expectedRevision;
  int _draftSession = 0;

  @override
  void initState() {
    super.initState();
    _articleDraft.reset('');
  }

  @override
  void dispose() {
    _articleDraft.dispose();
    _body.dispose();
    super.dispose();
  }

  void _startEdit(Fog fog, int? revision) {
    final isEmpty =
        _body.text.isEmpty && _hostedImages.isEmpty && _article == null;

    if (!StoredBody.editable(fog.content)) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('旧形式の本文は読み取り専用です')));
      return;
    }
    if (_isPosting || _pickingImages) return;
    if (!isEmpty) {
      showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('入力内容を破棄しますか？'),
          content: const Text('現在の入力内容を破棄して編集モードに切り替えます。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('キャンセル'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: TextButton.styleFrom(foregroundColor: Colors.red),
              child: const Text('破棄して編集'),
            ),
          ],
        ),
      ).then((confirmed) {
        if (confirmed == true && mounted) _applyEdit(fog, revision);
      });
    } else {
      _applyEdit(fog, revision);
    }
  }

  void _applyEdit(Fog fog, int? revision) {
    setState(() {
      _editingFog = fog;
      _hostedImages = const [];
      _saveError = null;
      _expectedRevision = revision;
      final parts = FogArticleMarkdown.split(StoredBody.text(fog.content));
      _articleDraft.reset(parts.body, saved: parts.article);
      _body.load(fog.content);
      _draftSession++;
    });
  }

  void _cancelEdit() {
    setState(() {
      _editingFog = null;
      _saveError = null;
      _articleDraft.reset('');
      _body.clear();
      _draftSession++;
    });
  }

  bool _canSubmit(String text) =>
      !_isPosting &&
      !_pickingImages &&
      (text.trim().isNotEmpty ||
          _article != null ||
          _hostedImages.isNotEmpty ||
          (_editingFog?.imageAttachmentIds.isNotEmpty ?? false));

  Future<void> _handlePost() async {
    if (!_canSubmit(_body.text)) return;
    final content = _body.storedBody(article: _article);
    final tags = FogReferences.values(
      _body.text,
      FogReferenceKind.tag,
    ).toList();
    setState(() {
      _isPosting = true;
      _saveError = null;
    });

    try {
      if (_editingFog != null) {
        await ref
            .read(fogsProvider.notifier)
            .editFog(
              _editingFog!.id,
              content,
              tags: tags,
              locationJson: _editingFog!.locationJson,
              expectedRevision: _expectedRevision,
            );
        if (mounted) {
          setState(() {
            _editingFog = null;
            _articleDraft.reset('');
            _body.clear();
            _draftSession++;
          });
        }
      } else {
        final notifier = ref.read(fogsProvider.notifier);
        if (_hostedImages.isNotEmpty && notifier is D1Fogs) {
          await notifier.addFogWithImages(
            content,
            tags: tags,
            images: _hostedImages,
          );
        } else {
          await notifier.addFog(content, tags: tags);
        }
        if (mounted) {
          revealLatestFog(ref);
          setState(() {
            _hostedImages = const [];
            _articleDraft.reset('');
            _body.clear();
            _draftSession++;
          });
        }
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
    ref.listen<Fog?>(fogEditRequestProvider, (_, fog) {
      if (fog != null) {
        final request = ref.read(fogEditRequestProvider.notifier);
        _startEdit(fog, request.revision);
        request.clear();
      }
    });

    final l10n = captureStrings(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isEditMode = _editingFog != null;
    final hosted = ref.watch(fogsProvider.notifier) is D1Fogs;

    final submit = ValueListenableBuilder<TextEditingValue>(
      valueListenable: _body,
      builder: (context, draft, _) => FogComposerSubmit(
        // Keep the existing UI-test hook on the actual button.
        buttonKey: const ValueKey('inline-fog-submit'),
        onPressed: _canSubmit(draft.text) ? _handlePost : null,
        posting: _isPosting,
        label: isEditMode ? l10n.saveFogEdit : l10n.postFog,
      ),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        fogTimelineSideInset,
        0,
        fogTimelineSideInset,
        10,
      ),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: fogTimelineLaneWidth),
          child: SizedBox(
            width: double.infinity,
            child: Card(
              key: const ValueKey('inline-fog-composer-card'),
              margin: EdgeInsets.zero,
              elevation: 0,
              color: colorScheme.surfaceContainerLow,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: colorScheme.outlineVariant),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 4, 8, 3),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_hostedImages.isNotEmpty)
                      FogImageDraftPreviews(
                        images: _hostedImages,
                        onRemove: _isPosting || _pickingImages
                            ? null
                            : _removeHostedImage,
                      ),
                    if (isEditMode)
                      Padding(
                        padding: const EdgeInsets.only(left: 12),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                l10n.editFog,
                                style: theme.textTheme.titleSmall,
                              ),
                            ),
                            TextButton(
                              onPressed: _isPosting ? null : _cancelEdit,
                              child: Text(l10n.cancel),
                            ),
                          ],
                        ),
                      ),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: MediaQuery.sizeOf(context).height * 0.5,
                      ),
                      child: FogdropEditor(
                        dailyNoteActions: ref.watch(dailyNotesEnabledProvider)
                            ? DailyNoteEditorActions(
                                pickDate: () => pickDailyNoteDate(context),
                              )
                            : null,
                        key: ValueKey(_draftSession),
                        controller: _body,
                        compact: true,
                        growWithContent: true,
                        enabled: !_isPosting,
                        onSubmitShortcut: _handlePost,
                        // The composer stays under the opened Drop, so the
                        // draft is still here when the writer comes back.
                        onOpenLink: (title) =>
                            openDropReference(context, ref, title),
                        autofocus: _draftSession != 0,
                        captureChrome: FogCaptureChrome(
                          hint: l10n.fogDraftHint,
                          submit: submit,
                          leading: hosted && !isEditMode
                              ? IconButton(
                                  icon: const Icon(
                                    Icons.image_outlined,
                                    size: 18,
                                  ),
                                  tooltip: l10n.attachFogImage,
                                  onPressed: _isPosting || _pickingImages
                                      ? null
                                      : _pickHostedImages,
                                )
                              : null,
                          feedback: _saveError != null
                              ? Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                  child: FogSaveFeedback(error: _saveError!),
                                )
                              : null,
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
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
