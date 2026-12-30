import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/mastodon_oauth_provider.dart';
import '../../providers/mastodon_source_provider.dart';
import '../../repositories/mastodon_public_repository.dart';

/// Filter the same loaded OAuth posts as Timeline, or the local public cache.
/// Never send a Drop's title, query or dates to the Mastodon server or fetch
/// older pages just by opening a Drop.
final mastodonStreamCacheProvider = Provider<MastodonSourceState?>((ref) {
  final oauth = ref.watch(mastodonOAuthDisplaySourceProvider);
  if (oauth != null) return oauth;
  final state = ref.watch(mastodonSourceProvider).asData?.value;
  return state?.enabled == true && state?.account != null ? state : null;
});

final _hashtag = RegExp(
  r'(?:^|[^\p{L}\p{M}\p{N}_/#%-])#([\p{L}\p{M}\p{N}_]+(?:-[\p{L}\p{M}\p{N}_]+)*)',
  unicode: true,
);

bool mastodonStreamMatches(
  MastodonPost post,
  String query, {
  int? from,
  int? before,
  int? year,
  int? month,
  int? weekday,
}) {
  final stamp = post.createdAt.millisecondsSinceEpoch;
  if ((from != null && stamp < from) || (before != null && stamp >= before)) {
    return false;
  }
  final date = post.createdAt.toLocal();
  if ((year != null && year != date.year) ||
      (month != null && month != date.month) ||
      (weekday != null && weekday != date.weekday % 7)) {
    return false;
  }
  final term = query.trim().toLowerCase();
  if (term.isEmpty) return true;
  final text = post.text.toLowerCase();
  if (term.startsWith('#')) {
    return _hashtag
        .allMatches(text)
        .any((tag) => tag.group(1) == term.substring(1));
  }
  return text.contains(term);
}
