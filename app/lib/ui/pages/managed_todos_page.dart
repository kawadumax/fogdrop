import 'package:flutter/material.dart';
import 'package:fogdrop/ui/components/water_motion.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../editor/fog_markdown_reader.dart';
import '../../editor/managed_todo.dart';
import '../../editor/stored_body.dart';
import '../../providers/drops_provider.dart';
import '../../providers/fogs_provider.dart';
import '../../repositories/fog_repository.dart';
import 'package:fogdrop/models/drop_data.dart';
import '../components/daily_note_actions.dart';
import '../components/managed_todo_badge.dart';
import 'drop_editor_page.dart';

class _TodoRow {
  const _TodoRow(this.todo, this.markdown, {this.fog, this.drop});
  final ManagedTodo todo;
  final String markdown;
  final FogTimelineEntry? fog;
  final DropData? drop;

  int get createdAt => (drop?.createdAt ?? fog!.item.createdAt).toInt();
}

final _rows = FutureProvider.autoDispose<List<_TodoRow>>((ref) async {
  final fogs = ref.watch(fogsProvider.notifier);
  final drops = await ref.watch(dropsProvider.future);
  var rows = <_TodoRow>[];
  for (final fog in await fogs.managedTodoHistory()) {
    final markdown = StoredBody.text(fog.item.fogContent!);
    rows.addAll(
      ManagedTodos.read(
        markdown,
      ).map((todo) => _TodoRow(todo, markdown, fog: fog)),
    );
  }
  for (final drop in drops) {
    if (!StoredBody.editable(drop.content)) continue;
    final markdown = StoredBody.text(drop.content);
    rows.addAll(
      ManagedTodos.read(
        markdown,
      ).map((todo) => _TodoRow(todo, markdown, drop: drop)),
    );
  }
  rows.sort((a, b) {
    final date = b.createdAt.compareTo(a.createdAt);
    return date == 0 ? a.todo.offset.compareTo(b.todo.offset) : date;
  });
  return rows;
});

class ManagedTodosPage extends ConsumerStatefulWidget {
  const ManagedTodosPage({super.key});

  @override
  ConsumerState<ManagedTodosPage> createState() => _ManagedTodosPageState();
}

class _ManagedTodosPageState extends ConsumerState<ManagedTodosPage> {
  bool _showClosed = false;
  bool _busy = false;

  String _strings(String ja, String en) =>
      Localizations.localeOf(context).languageCode == 'ja' ? ja : en;

  Future<void> _save(_TodoRow row, ManagedTodoStatus next) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final stored = row.drop?.content ?? row.fog!.item.fogContent!;
      final body = StoredBody.withMarkdownStatuses(
        stored,
        row.todo.changeIn(row.markdown, next),
      );
      if (body == null) throw StateError('task_not_matched');
      if (row.drop case final drop?) {
        await ref
            .read(dropsProvider.notifier)
            .editDropFromSnapshot(
              drop,
              body,
              title: drop.title,
              tags: drop.tags,
            );
      } else {
        await ref
            .read(fogsProvider.notifier)
            .editManagedTodoFog(row.fog!, body);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _strings(
                'タスクを更新できませんでした。最新の内容を読み直します。',
                'Could not update the task. Reloading the latest content.',
              ),
            ),
          ),
        );
        if (row.drop != null) {
          try {
            await ref.read(dropsProvider.notifier).refreshDrops();
          } catch (_) {
            // Keep the failed change visible and allow manual retry.
          }
        }
      }
    } finally {
      if (mounted) {
        ref.invalidate(_rows);
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _openSource(_TodoRow row) async {
    if (row.drop case final drop?) {
      final fresh = await ref.read(dropsProvider.notifier).getDropById(drop.id);
      if (!mounted) return;
      if (fresh == null) {
        ref.invalidate(_rows);
        return;
      }
      await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => DropEditorPage(existingDrop: fresh)),
      );
    } else {
      final date = _date(row);
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => Scaffold(
            appBar: AppBar(title: Text('Fog · $date')),
            body: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Consumer(
                  builder: (context, ref, _) => FogMarkdownReader(
                    markdown: row.markdown,
                    onTapLink: (title) =>
                        openDropReference(context, ref, title),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    if (mounted) ref.invalidate(_rows);
  }

  String _date(_TodoRow row) => MaterialLocalizations.of(
    context,
  ).formatShortDate(DateTime.fromMillisecondsSinceEpoch(row.createdAt));

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(_rows);
    return Scaffold(
      appBar: AppBar(title: Text(_strings('タスク', 'Tasks'))),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: async.when(
            loading: () => const Center(child: WaterLoader()),
            error: (_, _) => Center(
              child: TextButton(
                onPressed: () => ref.invalidate(_rows),
                child: Text(_strings('読み直す', 'Retry')),
              ),
            ),
            data: (all) {
              final rows = all.where(
                (r) => _showClosed || r.todo.status.isOpen,
              );
              return RefreshIndicator(
                onRefresh: () => ref.refresh(_rows.future),
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: [
                    SwitchListTile(
                      title: Text(
                        _strings('完了・中止も表示', 'Include done and cancelled'),
                      ),
                      value: _showClosed,
                      onChanged: (value) => setState(() => _showClosed = value),
                    ),
                    if (rows.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          _strings(
                            'タスクはありません。Fog や Drop に「- TODO 内容」と書くと表示されます。',
                            'No tasks. Write “- TODO task” in any Fog or Drop to show it here.',
                          ),
                        ),
                      ),
                    for (final row in rows) ...[
                      ListTile(
                        leading: ManagedTodoBadge(
                          row.todo.status,
                          onChange: _busy
                              ? null
                              : (status) => _save(row, status),
                        ),
                        title: Text(row.todo.label),
                        subtitle: Text(
                          row.drop != null
                              ? 'Drop · ${row.drop!.title ?? _date(row)}'
                              : 'Fog · ${_date(row)}',
                        ),
                        trailing: const Icon(Icons.open_in_new, size: 18),
                        onTap: () async {
                          try {
                            await _openSource(row);
                          } catch (_) {
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  _strings(
                                    '元のメモを開けませんでした',
                                    'Could not open source',
                                  ),
                                ),
                              ),
                            );
                          }
                        },
                      ),
                      const Divider(height: 1, indent: 16, endIndent: 16),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
