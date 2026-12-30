import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../repositories/mastodon_public_repository.dart';

final mastodonRepositoryProvider = Provider<MastodonPublicRepository>((ref) {
  final repository = MastodonPublicRepository();
  ref.onDispose(repository.dispose);
  return repository;
});

final mastodonClockProvider = Provider<DateTime Function()>(
  (_) => DateTime.now,
);

class MastodonSourceState {
  const MastodonSourceState({
    this.account,
    this.enabled = false,
    this.posts = const [],
    this.cursor,
    this.lastAttempt,
    this.refreshing = false,
    this.failed = false,
  });
  final MastodonAccount? account;
  final bool enabled;
  final List<MastodonPost> posts;
  final String? cursor;
  final DateTime? lastAttempt;
  final bool refreshing;
  final bool failed;
}

final mastodonSourceProvider =
    AsyncNotifierProvider<MastodonSource, MastodonSourceState>(
      MastodonSource.new,
    );

/// Configuration and cache are local to this browser/device in this version.
/// No polling timer or scheduled Worker job; consumers trigger foreground checks.
class MastodonSource extends AsyncNotifier<MastodonSourceState> {
  static const _key = 'official_plugins.v1.mastodon.public';
  static const _cooldown = Duration(minutes: 15);
  static const _limit = 150;
  int _configurationVersion = 0;
  final _individualLoads = <String>{};
  Future<void> _writes = Future.value();

  @override
  Future<MastodonSourceState> build() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return const MastodonSourceState();
    try {
      final saved = jsonDecode(raw) as Map<String, dynamic>;
      final account = MastodonAccount.parse(saved['account'] as String? ?? '');
      if (account == null) return const MastodonSourceState();
      return MastodonSourceState(
        account: account,
        enabled: saved['enabled'] == true,
        cursor: saved['cursor'] as String?,
        lastAttempt: DateTime.tryParse(saved['attempt'] as String? ?? ''),
        posts: [
          for (final post in (saved['posts'] as List).take(_limit))
            MastodonPost.fromCache(post as Map<String, dynamic>, account),
        ],
      );
    } on Object {
      return const MastodonSourceState();
    }
  }

  Future<void> _persist(MastodonSourceState next) {
    final document = jsonEncode({
      'account': next.account?.handle,
      'enabled': next.enabled,
      'cursor': next.cursor,
      'attempt': next.lastAttempt?.toUtc().toIso8601String(),
      'posts': next.posts.map((post) => post.toJson()).toList(),
    });
    final write = _writes.then((_) async {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setString(_key, document)) {
        throw StateError('Could not store the Mastodon preference');
      }
    });
    _writes = write.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return write;
  }

  Future<void> configure(MastodonAccount account) async {
    final before = await future;
    if (!ref.mounted) return;
    final version = ++_configurationVersion;
    final same =
        before.account?.handle.toLowerCase() == account.handle.toLowerCase();
    final next = MastodonSourceState(
      account: account,
      enabled: true,
      cursor: same ? before.cursor : null,
      posts: same ? before.posts : const [],
    );
    // Change the in-memory generation before any in-flight request can publish.
    state = AsyncData(next);
    await _persist(next);
    if (ref.mounted && version == _configurationVersion)
      await refresh(force: true);
  }

  Future<void> disable() async {
    final before = await future;
    if (!ref.mounted) return;
    _configurationVersion++;
    final next = MastodonSourceState(
      account: before.account,
      posts: before.posts,
      cursor: before.cursor,
      lastAttempt: before.lastAttempt,
    );
    state = AsyncData(next);
    await _persist(next);
  }

  Future<MastodonPostRefresh> refreshPost(String id) async {
    final before = state.asData?.value;
    final account = before?.account;
    if (before == null ||
        account == null ||
        !before.enabled ||
        before.refreshing ||
        !before.posts.any((post) => post.id == id)) {
      return MastodonPostRefresh.busy;
    }
    final generation = _configurationVersion;
    final operation = '$generation/$id';
    if (!_individualLoads.add(operation)) return MastodonPostRefresh.busy;
    try {
      final updated = await ref
          .read(mastodonRepositoryProvider)
          .fetchPost(account, id);
      if (!ref.mounted || generation != _configurationVersion) {
        return MastodonPostRefresh.busy;
      }
      final current = state.requireValue;
      final next = MastodonSourceState(
        account: account,
        enabled: true,
        posts: [
          for (final post in current.posts) post.id == id ? updated : post,
        ],
        cursor: current.cursor,
        lastAttempt: current.lastAttempt,
        failed: current.failed,
      );
      // Queue writes in publication order so another individual refresh
      // merges with this result instead of overwriting a stale snapshot.
      state = AsyncData(next);
      await _persist(next);
      return MastodonPostRefresh.updated;
    } on MastodonReadException catch (error) {
      return error.statusCode == 404
          ? MastodonPostRefresh.unavailable
          : MastodonPostRefresh.failed;
    } catch (_) {
      return MastodonPostRefresh.failed;
    } finally {
      _individualLoads.remove(operation);
    }
  }

  Future<void> refresh({bool force = false}) async {
    try {
      await future;
    } catch (_) {
      // Optional source failure must not interrupt the primary timeline.
      return;
    }
    if (!ref.mounted) return;
    final before = state.asData?.value;
    final account = before?.account;
    if (before == null ||
        account == null ||
        !before.enabled ||
        before.refreshing ||
        _individualLoads.any(
          (key) => key.startsWith('$_configurationVersion/'),
        )) {
      return;
    }
    final now = ref.read(mastodonClockProvider)();
    if (!force &&
        before.lastAttempt != null &&
        now.difference(before.lastAttempt!) < _cooldown)
      return;
    final generation = _configurationVersion;
    final progress = MastodonSourceState(
      account: account,
      enabled: true,
      posts: before.posts,
      cursor: before.cursor,
      lastAttempt: now,
      refreshing: true,
    );
    state = AsyncData(progress);
    try {
      await _persist(progress);
      if (!ref.mounted || generation != _configurationVersion) return;
      final pull = ref.read(mastodonRepositoryProvider);
      final result = await pull.fetch(account, cursor: before.cursor);
      // Manual refresh also re-reads the recent window so edits to recent
      // posts can replace their cached copies, even with no new posts.
      final recent = force && before.cursor != null
          ? await pull.fetch(account)
          : result;
      if (!ref.mounted || generation != _configurationVersion) return;
      final byId = {
        for (final p in before.posts) p.id: p,
        for (final p in result.posts) p.id: p,
        for (final p in recent.posts) p.id: p,
      };
      final posts = byId.values.toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      final next = MastodonSourceState(
        account: account,
        enabled: true,
        posts: posts.take(_limit).toList(growable: false),
        cursor: result.cursor ?? before.cursor,
        lastAttempt: now,
      );
      await _persist(next);
      if (ref.mounted && generation == _configurationVersion)
        state = AsyncData(next);
    } catch (_) {
      if (ref.mounted && generation == _configurationVersion) {
        state = AsyncData(
          MastodonSourceState(
            account: account,
            enabled: true,
            posts: before.posts,
            cursor: before.cursor,
            lastAttempt: now,
            failed: true,
          ),
        );
      }
    }
  }
}

enum MastodonPostRefresh { updated, unavailable, failed, busy }

/// Starts at most one refresh when a Timeline surface is mounted, keeping
/// cached posts immediately readable while the remote host is unavailable.
final mastodonTimelineSourceProvider = Provider.autoDispose<MastodonSourceState?>((
  ref,
) {
  final data = ref.watch(mastodonSourceProvider).asData?.value;
  if (data?.enabled != true) return null;
  if (data!.account != null && !data.refreshing) {
    final account = data.account;
    // The notifier de-duplicates simultaneous mounts and applies the cooldown.
    scheduleMicrotask(() {
      if (ref.mounted &&
          ref.read(mastodonSourceProvider).asData?.value.account == account) {
        unawaited(ref.read(mastodonSourceProvider.notifier).refresh());
      }
    });
  }
  return data;
});
