import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../repositories/ingest_repository.dart';

/// Null where there is no hosted server to post to (local databases, demo).
final ingestRepositoryProvider = Provider<IngestRepository?>((_) => null);

final ingestOverviewProvider = FutureProvider.autoDispose<IngestOverview?>((
  ref,
) async {
  final repository = ref.watch(ingestRepositoryProvider);
  return repository == null ? null : await repository.overview();
}, retry: (_, _) => null);
