import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../editor/fog_article.dart';

/// Observes the composer's plain Markdown without mutating its text, selection,
/// or IME composition. A card is optional and never gates saving the Fog.
final class FogArticleDraft {
  FogArticleDraft({
    required this.body,
    required this.onChanged,
    required this.enrich,
  }) {
    body.addListener(_onBodyChanged);
  }

  final TextEditingController body;
  final VoidCallback onChanged;
  final Future<FogArticle> Function(FogArticle) enrich;
  Set<Uri> _existing = {};
  String? _scannedText;
  FogArticle? article;
  FogArticle? _refreshed;
  bool _followsBody = false;
  bool _disposed = false;
  Timer? _timer;
  int _generation = 0;

  /// An existing Fog without a card must not grow one just by being reopened.
  /// A saved card that lacks what the server can now find (an image, the
  /// site's name, a description) is looked up again, so saving the edit
  /// brings the card up to date.
  void reset(String text, {FogArticle? saved, FogArticle? shared}) {
    _invalidate();
    _existing = FogArticle.linksIn(text).map((link) => link.url).toSet();
    _scannedText = text;
    _refreshed = null;
    article = shared ?? saved;
    _followsBody = article != null && _existing.contains(article!.url);
    if (shared != null) {
      _schedule(shared);
    } else if (saved != null &&
        (saved.description == null ||
            saved.thumbnail == null ||
            saved.siteName == null)) {
      _schedule(saved, refresh: true);
    }
  }

  /// Whether the card is still the one [saved] was, apart from the lookup
  /// [reset] started by itself. Closing without edits need not ask.
  bool unchangedFrom(FogArticle? saved) =>
      article == saved || (article != null && article == _refreshed);

  void _onBodyChanged() {
    final value = body.value;
    if ((value.composing.isValid && !value.composing.isCollapsed) ||
        _scannedText == value.text) {
      return;
    }
    _scannedText = value.text;
    final links = FogArticle.linksIn(value.text).toList();
    final urls = links.map((link) => link.url).toSet();
    // Removing and repasting an address is a new edit and can recreate its card.
    _existing.retainAll(urls);
    if (article != null && (!_followsBody || urls.contains(article!.url))) {
      return;
    }
    FogArticle? next;
    for (final link in links) {
      if (_existing.contains(link.url)) {
        continue;
      }
      next = link;
      break;
    }
    if (next == article) return;
    _invalidate();
    article = next;
    _followsBody = next != null;
    onChanged();
    if (next != null) _schedule(next);
  }

  void dismiss() {
    final current = article;
    if (current == null) return;
    _invalidate();
    // Dismissing one card should not immediately add the next old URL.
    _existing.addAll(FogArticle.linksIn(body.text).map((link) => link.url));
    article = null;
    _followsBody = false;
    onChanged();
  }

  void editTitle(FogArticle updated) {
    if (article?.url != updated.url || article == updated) return;
    _invalidate();
    article = updated;
    onChanged();
  }

  void _schedule(FogArticle candidate, {bool refresh = false}) {
    if (candidate.description != null && !refresh) return;
    final generation = _generation;
    _timer = Timer(const Duration(milliseconds: 550), () async {
      final value = await enrich(candidate);
      if (_disposed ||
          _generation != generation ||
          article != candidate ||
          value == candidate) {
        return;
      }
      article = value;
      if (refresh) _refreshed = value;
      onChanged();
    });
  }

  void _invalidate() {
    _generation++;
    _timer?.cancel();
  }

  void dispose() {
    _disposed = true;
    body.removeListener(_onBodyChanged);
    _invalidate();
  }
}
