import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../repositories/mastodon_oauth_repository.dart';
import '../repositories/mastodon_public_repository.dart';
import 'mastodon_source_provider.dart';

final mastodonOAuthRepositoryProvider = Provider<MastodonOAuthRepository?>((
  ref,
) {
  if (!kIsWeb || Uri.base.scheme != 'https') return null;
  final repository = MastodonOAuthRepository(Uri.parse(Uri.base.origin));
  ref.onDispose(repository.dispose);
  return repository;
});

class MastodonOAuthState {
  const MastodonOAuthState({
    this.settings = const MastodonOAuthStatus(),
    this.posts = const [],
    this.failed = false,
    this.before,
  });

  final MastodonOAuthStatus settings;
  final List<MastodonPost> posts;
  final bool failed;
  final String? before;
}

final mastodonOAuthProvider =
    AsyncNotifierProvider<MastodonOAuth, MastodonOAuthState>(MastodonOAuth.new);

/// OAuth data stays out of the device-local public Mastodon cache.
class MastodonOAuth extends AsyncNotifier<MastodonOAuthState> {
  int _generation = 0;
  DateTime? _lastRefresh;
  bool _refreshing = false;
  bool _refreshingPost = false;
  Future<MastodonOAuthState> _load(MastodonOAuthRepository repository) async {
    _lastRefresh = DateTime.now();
    final settings = await repository.status();
    final account = settings.account;
    final archiveAccount = settings.archiveAccount;
    if (archiveAccount != null) {
      try {
        final page = await repository.archive(
          archiveAccount,
          refresh: account != null && settings.archiving,
        );
        return MastodonOAuthState(
          settings: settings,
          posts: page.posts,
          before: page.before,
        );
      } catch (_) {
        try {
          final page = await repository.archive(archiveAccount);
          return MastodonOAuthState(
            settings: settings,
            posts: page.posts,
            before: page.before,
            failed: true,
          );
        } catch (_) {
          return MastodonOAuthState(settings: settings, failed: true);
        }
      }
    }
    if (account == null) return MastodonOAuthState(settings: settings);
    try {
      return MastodonOAuthState(
        settings: settings,
        posts: await repository.posts(account),
      );
    } on MastodonOAuthException catch (error) {
      if (error.statusCode == 401) {
        return MastodonOAuthState(
          settings: MastodonOAuthStatus(
            available: true,
            origin: settings.origin,
          ),
          failed: true,
        );
      }
      return MastodonOAuthState(settings: settings, failed: true);
    } catch (_) {
      return MastodonOAuthState(settings: settings, failed: true);
    }
  }

  @override
  Future<MastodonOAuthState> build() async {
    final repository = ref.watch(mastodonOAuthRepositoryProvider);
    return repository == null ? const MastodonOAuthState() : _load(repository);
  }

  Future<Uri> authorizationUrl() async {
    final view = await future;
    final origin = view.settings.origin;
    if (origin == null) throw const MastodonOAuthException(503);
    return ref.read(mastodonOAuthRepositoryProvider)!.authorizationUrl(origin);
  }

  Future<void> refresh({bool force = false}) async {
    if (_refreshing || _refreshingPost || !ref.mounted) return;
    // A tap during startup should still refresh after its status read.
    if (force && state.isLoading) {
      try {
        await future;
      } catch (_) {
        // A failed startup read can be retried manually.
      }
      if (!ref.mounted || _refreshing || _refreshingPost) return;
    }
    final before = state.asData?.value;
    final repository = ref.read(mastodonOAuthRepositoryProvider);
    if (repository == null ||
        state.isLoading ||
        (!force &&
            ((before?.settings.account == null &&
                    before?.settings.archiveAccount == null) ||
                (_lastRefresh != null &&
                    DateTime.now().difference(_lastRefresh!) <
                        const Duration(minutes: 15))))) {
      return;
    }
    _refreshing = true;
    final generation = _generation;
    try {
      final next = await _load(repository);
      if (ref.mounted && generation == _generation) state = AsyncData(next);
    } catch (_) {
      if (ref.mounted && generation == _generation && before != null) {
        state = AsyncData(
          MastodonOAuthState(
            settings: before.settings,
            posts: before.posts,
            before: before.before,
            failed: true,
          ),
        );
      }
    } finally {
      _refreshing = false;
    }
  }

  Future<void> loadOlderArchived() async {
    final before = await future;
    final account = before.settings.archiveAccount;
    final cursor = before.before;
    if (!ref.mounted || account == null || cursor == null || _refreshing)
      return;
    _refreshing = true;
    final generation = _generation;
    try {
      final repository = ref.read(mastodonOAuthRepositoryProvider)!;
      final next = await repository.archive(account, before: cursor);
      if (!ref.mounted || generation != _generation) return;
      final known = before.posts.map((post) => post.id).toSet();
      state = AsyncData(
        MastodonOAuthState(
          settings: before.settings,
          posts: [...before.posts, ...next.posts.where((p) => known.add(p.id))],
          before: next.before,
          failed: before.failed,
        ),
      );
    } finally {
      _refreshing = false;
    }
  }

  Future<MastodonPostRefresh> refreshPost(String postId) async {
    final before = state.asData?.value;
    final account = before?.settings.account;
    if (account == null) throw const MastodonOAuthException(401);
    if (_refreshing || _refreshingPost) return MastodonPostRefresh.busy;
    final repository = ref.read(mastodonOAuthRepositoryProvider);
    if (repository == null) return MastodonPostRefresh.failed;
    final generation = _generation;
    _refreshingPost = true;
    try {
      final updated = await repository.refreshPost(account, postId);
      if (!ref.mounted || generation != _generation) {
        return MastodonPostRefresh.busy;
      }
      final current = state.asData?.value;
      if (current == null ||
          current.settings.account?.handle != account.handle) {
        return MastodonPostRefresh.busy;
      }
      state = AsyncData(
        MastodonOAuthState(
          settings: current.settings,
          posts: [
            for (final post in current.posts)
              if (post.id == postId) updated else post,
          ],
          before: current.before,
          failed: current.failed,
        ),
      );
      return MastodonPostRefresh.updated;
    } on MastodonOAuthException catch (error) {
      if (error.statusCode == 404) return MastodonPostRefresh.unavailable;
      if (error.statusCode == 401 || error.statusCode == 409) rethrow;
      return MastodonPostRefresh.failed;
    } catch (_) {
      return MastodonPostRefresh.failed;
    } finally {
      _refreshingPost = false;
    }
  }

  Future<void> removeArchived(String postId) async {
    final before = await future;
    if (!ref.mounted || before.settings.archiveAccount == null) return;
    final repository = ref.read(mastodonOAuthRepositoryProvider)!;
    final generation = ++_generation;
    await repository.removeArchived(postId);
    if (!ref.mounted || generation != _generation) return;
    final current = state.asData?.value ?? before;
    state = AsyncData(
      MastodonOAuthState(
        settings: current.settings,
        posts: current.posts.where((post) => post.id != postId).toList(),
        before: current.before,
        failed: current.failed,
      ),
    );
  }

  Future<bool> disconnect() async {
    final before = await future;
    final repository = ref.read(mastodonOAuthRepositoryProvider);
    if (!ref.mounted || repository == null) return false;
    final generation = ++_generation;
    // Hide live content until the disconnected, Fogdrop-only view is read.
    state = AsyncData(
      MastodonOAuthState(
        settings: MastodonOAuthStatus(
          available: before.settings.available,
          origin: before.settings.origin,
        ),
      ),
    );
    try {
      final revoked = await repository.disconnect();
      final next = await _load(repository);
      if (ref.mounted && generation == _generation) state = AsyncData(next);
      return revoked;
    } catch (_) {
      return false;
    }
  }
}

/// Resolves the same OAuth account and loaded posts for Timeline and Stream.
final mastodonOAuthDisplaySourceProvider =
    Provider.autoDispose<MastodonSourceState?>((ref) {
      final oauth = ref.watch(mastodonOAuthProvider).value;
      final account = oauth?.settings.archiveAccount ?? oauth?.settings.account;
      if (account == null) return null;
      return MastodonSourceState(
        account: account,
        enabled: true,
        posts: oauth!.posts,
      );
    });

final mastodonDisplayTimelineProvider =
    Provider.autoDispose<MastodonSourceState?>((ref) {
      final oauth = ref.watch(mastodonOAuthDisplaySourceProvider);
      if (oauth != null || ref.watch(mastodonWorkerConnectionProvider)) {
        return oauth;
      }
      return ref.watch(mastodonTimelineSourceProvider);
    });

/// The Worker offers the Mastodon connection, so the per-device public
/// account setting is not used. While its status is loading, assume it does.
final mastodonWorkerConnectionProvider = Provider.autoDispose<bool>((ref) {
  if (ref.watch(mastodonOAuthRepositoryProvider) == null) return false;
  final oauth = ref.watch(mastodonOAuthProvider);
  if (oauth.hasError && !oauth.hasValue) return false;
  return oauth.value?.settings.available ?? true;
});
