import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../editor/fog_markdown_reader.dart';
import '../../editor/fog_references.dart';
import '../../editor/stored_body.dart';
import '../../l10n/app_localizations.dart';
import '../../providers/fogs_provider.dart';
import 'package:fogdrop/models/timeline_item.dart';

/// The Fogs that link to a Drop with `[[value]]` (its backlinks).
///
/// A tapped `#tag` opens the tag's Drop and its Stream instead (#163).
class FogReferenceResultsPage extends ConsumerStatefulWidget {
  const FogReferenceResultsPage({super.key, required this.value});

  /// The Drop's title, or `date:YYYY-MM-DD` for a daily note.
  final String value;

  @override
  ConsumerState<FogReferenceResultsPage> createState() =>
      _FogReferenceResultsPageState();
}

class _FogReferenceResultsPageState
    extends ConsumerState<FogReferenceResultsPage> {
  bool _loadingOlder = false;
  final _linkCache = <String, Set<String>>{};

  bool _matches(TimelineItem row) {
    if (row.itemType != 'fog' || row.fogId == null) return false;
    final raw = row.fogContent ?? '';
    if (!raw.contains('[[')) return false;
    return _linkCache
        .putIfAbsent(
          raw,
          () => FogReferences.values(
            StoredBody.text(raw),
            FogReferenceKind.dropLink,
          ),
        )
        .contains(widget.value);
  }

  Future<void> _loadOlder() async {
    if (_loadingOlder) return;
    setState(() => _loadingOlder = true);
    try {
      await ref.read(fogsProvider.notifier).loadMore();
    } on Object {
      if (mounted) {
        final l10n = AppLocalizations.of(context)!;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.fogReferenceLoadFailed)));
      }
    } finally {
      if (mounted) setState(() => _loadingOlder = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final asyncRows = ref.watch(fogsProvider);
    final l10n = AppLocalizations.of(context)!;
    final rows = (asyncRows.value ?? const <TimelineItem>[])
        .where(_matches)
        .toList();
    final canLoadOlder = ref.read(fogsProvider.notifier).canLoadMore;
    final title = l10n.fogBacklinksTitle(widget.value);
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.all(12),
            children: [
              if (rows.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    asyncRows.hasError
                        ? l10n.fogReferenceLoadFailed
                        : asyncRows.isLoading
                        ? l10n.loading
                        : canLoadOlder
                        ? l10n.fogReferenceNoLoadedMatches
                        : l10n.fogReferenceNoMatches,
                  ),
                ),
              for (final row in rows)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          MaterialLocalizations.of(context).formatShortDate(
                            DateTime.fromMillisecondsSinceEpoch(
                              row.createdAt.toInt(),
                            ),
                          ),
                          style: Theme.of(context).textTheme.labelMedium,
                        ),
                        const SizedBox(height: 6),
                        FogMarkdownReader(
                          markdown: StoredBody.text(row.fogContent ?? ''),
                        ),
                      ],
                    ),
                  ),
                ),
              if (canLoadOlder)
                Align(
                  child: TextButton(
                    onPressed: _loadingOlder || asyncRows.isLoading
                        ? null
                        : _loadOlder,
                    child: Text(
                      _loadingOlder ? l10n.loading : l10n.fogReferenceLoadOlder,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
