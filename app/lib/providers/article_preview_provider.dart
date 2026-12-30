import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../repositories/article_preview_repository.dart';

/// Null where no Fogdrop Worker is reachable (local databases, the demo).
final articlePreviewProvider = Provider<ArticlePreviewRepository?>(
  (_) => null,
);
