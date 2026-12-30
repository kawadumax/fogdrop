import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../editor/fog_card_reader.dart';
import '../../editor/fog_markdown_reader.dart';
import '../../editor/stored_body.dart';
import '../../editor/fog_article.dart';
import 'fog_article_card.dart';

import '../../providers/fogs_provider.dart';
import '../../repositories/fog_api_exception.dart';
import 'package:fogdrop/models/timeline_item.dart';
import 'fog_capture_feedback.dart';

/// Displays a Fog in either Timeline or Stream, with an optional editable
/// snapshot of the same Fog. Other search results remain read-only.
class FogTaskBody extends ConsumerStatefulWidget {
  const FogTaskBody({
    super.key,
    required this.storedBody,
    this.fog,
    this.expectedRevision,
    this.onTapTag,
    this.onTapLink,
    this.cardReader = false,
  });

  final String storedBody;
  final TimelineItem? fog;
  final int? expectedRevision;
  final ValueChanged<String>? onTapTag;
  final ValueChanged<String>? onTapLink;

  /// Timeline and Stream cards draw the body with [FogCardReader], which is
  /// much lighter than a read-only editor per card (#165).
  final bool cardReader;

  @override
  ConsumerState<FogTaskBody> createState() => _FogTaskBodyState();
}

class _FogTaskBodyState extends ConsumerState<FogTaskBody> {
  String? _optimisticContent;
  String? _pendingOriginal;
  Object? _taskSaveError;
  bool _savingMarkdownTask = false;

  void _showUnsupportedTask() {
    final l10n = captureStrings(context);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(l10n.fogTaskEditInSource)));
  }

  Future<void> _saveMarkdownTask(String original, String updated) async {
    final item = widget.fog;
    final id = item?.fogId;
    if (_savingMarkdownTask ||
        id == null ||
        item == null ||
        item.fogContent != original ||
        !StoredBody.editable(original)) {
      return;
    }
    final notifier = ref.read(fogsProvider.notifier);
    final revision = widget.expectedRevision;
    if (notifier.isRemoteTimeline &&
        (revision == null || notifier.fogRevision(id) != revision)) {
      setState(() => _taskSaveError = FogApiException(412, 'stale_revision'));
      return;
    }
    final String body;
    if (StoredBody.isDocument(original)) {
      // Only the checkbox changes; the rest of the document stays as stored.
      final merged = StoredBody.withMarkdownStatuses(original, updated);
      if (merged == null) {
        _showUnsupportedTask();
        return;
      }
      body = merged;
    } else {
      final article = FogArticleMarkdown.split(
        StoredBody.text(original),
      ).article;
      body = StoredBody.encode(FogArticleMarkdown.join(updated, article));
    }
    setState(() {
      _savingMarkdownTask = true;
      _taskSaveError = null;
      _optimisticContent = body;
      _pendingOriginal = original;
    });
    try {
      await notifier.editFog(
        id,
        body,
        tags: item.fogTags,
        locationJson: item.fogLocationJson,
        expectedRevision: revision,
      );
    } catch (error) {
      if (mounted) setState(() => _taskSaveError = error);
    } finally {
      if (mounted) {
        setState(() {
          _savingMarkdownTask = false;
          _optimisticContent = null;
          _pendingOriginal = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final original = widget.storedBody;
    final optimistic = _optimisticContent;
    final content =
        optimistic != null && widget.fog?.fogContent == _pendingOriginal
        ? optimistic
        : original;
    final parts = fogCardTextOf(content);
    final markdown = parts.body;
    final hasText = StoredBody.emptyIfBlank(markdown).isNotEmpty;
    if (!hasText && parts.article == null) {
      return const SizedBox.shrink();
    }
    final ValueChanged<String>? onTaskToggle =
        widget.fog?.fogId != null &&
            widget.fog?.fogContent == original &&
            StoredBody.editable(original)
        ? (updated) => _saveMarkdownTask(original, updated)
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (hasText)
          if (widget.cardReader)
            FogCardReader(
              markdown: markdown,
              onTapTag: widget.onTapTag,
              onTapLink: widget.onTapLink,
              onTaskToggle: onTaskToggle,
              onTaskUnavailable: _showUnsupportedTask,
            )
          else
            FogMarkdownReader(
              markdown: markdown,
              onTapTag: widget.onTapTag,
              onTapLink: widget.onTapLink,
              onTaskToggle: onTaskToggle,
              onTaskUnavailable: _showUnsupportedTask,
            ),
        if (parts.article case final article?) FogArticleCard(article: article),
        if (_taskSaveError case final error?)
          FogSaveFeedback(error: error, taskToggle: true),
      ],
    );
  }
}
