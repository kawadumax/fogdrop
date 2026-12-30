import 'dart:convert';
import 'dart:typed_data' show BytesBuilder;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import 'app.dart';
import 'main_web_demo.dart' show BrowserContext;
import 'providers/d1_drops_provider.dart';
import 'providers/drop_context_provider.dart';
import 'providers/drops_provider.dart';
import 'providers/native_device_ui_provider.dart';
import 'providers/official_plugin_settings.dart';
import 'providers/drop_activity_provider.dart';
import 'providers/ingest_provider.dart';
import 'providers/article_preview_provider.dart';
import 'providers/weather_provider.dart';
import 'providers/app_update_provider.dart';
import 'services/app_update_service.dart';
import 'providers/mastodon_oauth_provider.dart';
import 'repositories/drop_activity_repository.dart';
import 'repositories/ingest_repository.dart';
import 'repositories/article_preview_repository.dart';
import 'repositories/weather_repository.dart';
import 'repositories/mastodon_oauth_repository.dart';
import 'ui/components/daily_note_stream.dart';
import 'ui/layouts/home_layout.dart';
import 'providers/d1_fogs_provider.dart';
import 'providers/fogs_provider.dart';
import 'repositories/d1_fog_repository.dart';
import 'repositories/d1_drop_repository.dart';
import 'repositories/device_fog_http_client.dart';
import 'deployment/deployment_origins.dart';
import 'deployment/server_origin.dart';
import 'native_preview_session.dart';
import 'theme/design_tokens.dart';

/// Entry point of the paired Android app (Dogfood and test APKs). It shows the
/// same Home layout, settings and daily note as the Web app, reached through
/// the Worker's device API with the token saved at pairing. The Worker is the
/// one chosen in the app, or else the build's default (#146).
const channel = MethodChannel('fogdrop/preview_vault');

/// Whether [origin] is the maintainer's Dogfood Worker.
bool isDogfoodOrigin(Uri origin) =>
    dogfoodOrigin != '' && parseServerOrigin(dogfoodOrigin) == origin;

class AndroidVault implements Vault {
  AndroidVault(this.origin);

  /// The Worker this credential belongs to. One saved for another Worker is
  /// never used.
  final Uri origin;

  @override
  Future<Credential?> read() async {
    final result = await channel.invokeMethod<String>('read');
    if (result == null) return null;
    final data = jsonDecode(result) as Map;
    // Credentials saved by the old single-path builds, or for another Worker,
    // can't be used here.
    final saved = data['origin'];
    if (saved is! String ||
        parseServerOrigin(saved) != origin ||
        data['sharedDevicePath'] != true) {
      await clear();
      return null;
    }
    return (token: data['token'] as String, expiry: data['expiry'] as int);
  }

  @override
  Future<void> write(Credential entry) => channel.invokeMethod<void>(
    'write',
    jsonEncode({
      'origin': origin.toString(),
      'sharedDevicePath': true,
      'token': entry.token,
      'expiry': entry.expiry,
    }),
  );
  @override
  Future<void> clear() => channel.invokeMethod<void>('clear');
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(createPreviewApp());
}

Widget createPreviewApp({http.Client Function()? createClient}) =>
    _PreviewApp(createClient: createClient ?? http.Client.new);

class _PreviewApp extends StatefulWidget {
  const _PreviewApp({required this.createClient});

  final http.Client Function() createClient;

  @override
  State<_PreviewApp> createState() => _PreviewAppState();
}

class _PreviewAppState extends State<_PreviewApp> {
  late final http.Client _pairingClient = widget.createClient();
  static const _servers = ServerOriginStore();

  /// The Worker in use, or null while the app asks for one.
  Session? _current;
  Session get _session => _current!;
  bool _checking = true;
  bool _connected = false;
  bool _storageError = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    Uri? origin;
    try {
      origin = await _servers.read();
    } catch (_) {
      // An unreadable choice falls back to the build's default.
    }
    origin ??= buildServerOrigin;
    if (!mounted) return;
    if (origin == null) {
      setState(() => _checking = false);
      return;
    }
    _useServer(origin);
    await _restore();
  }

  void _useServer(Uri origin) {
    _current = Session(origin, AndroidVault(origin), _pairingClient);
  }

  /// Keeps [origin], checked by the server screen, and goes on to pairing.
  Future<void> _chooseServer(Uri origin) async {
    await _servers.write(origin);
    if (!mounted) return;
    setState(() {
      _generation++;
      _connected = false;
      _checking = true;
      _useServer(origin);
    });
    await _restore();
  }

  /// Signs out of this Worker and asks for a server again. The old address
  /// stays filled in.
  Future<void> _changeServer() async {
    final session = _current;
    if (session != null) {
      try {
        await session.vault.clear();
      } catch (_) {
        // The credential belongs to the old Worker and is never used again.
      }
    }
    if (!mounted) return;
    setState(() {
      _generation++;
      _connected = false;
      _storageError = false;
      _editing = session?.origin;
      _current = null;
    });
  }

  /// The address shown in the server screen when it is opened to change it.
  Uri? _editing;

  Future<void> _restore() async {
    try {
      final saved = await _session.current().timeout(
        const Duration(seconds: 5),
      );
      if (!mounted) return;
      setState(() {
        _connected = saved != null;
        _checking = false;
        _storageError = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _storageError = true;
          _checking = false;
        });
      }
    }
  }

  Future<void> _pair(String code) async {
    await _session.pair(code);
    if (mounted) {
      setState(() {
        _generation++;
        _connected = true;
      });
    }
  }

  Future<void> _disconnect(int generation) async {
    if (!mounted || generation != _generation || !_connected) return;
    // Keep a failing vault from silently retaining a revoked token in the UI.
    try {
      await _session.vault.clear();
    } finally {
      if (mounted && generation == _generation) {
        setState(() {
          _generation++;
          _connected = false;
        });
      }
    }
  }

  DeviceFogHttpClient _device(int generation) => DeviceFogHttpClient(
    origin: _session.origin,
    transport: widget.createClient(),
    readToken: () async {
      if (!_connected || generation != _generation) return null;
      final token = (await _session.current())?.token;
      if (token == null) await _disconnect(generation);
      return token;
    },
    onUnauthorized: () => _disconnect(generation),
    onTokenExpiry: (token, expiry) async {
      if (_connected && generation == _generation) {
        await _session.extend(token, expiry);
      }
    },
  );
  D1Fogs _timeline(int generation) => D1Fogs(
    repository: D1FogRepository(
      client: _device(generation),
      origin: _session.origin,
    ),
    indexReferences: true,
  );

  Future<Uint8List> _loadFogImage(String path, int generation) async {
    if (!RegExp(
      r'^/api/v1/fogs/[a-f0-9-]{36}/images/[a-f0-9]{64}$',
    ).hasMatch(path)) {
      throw const FormatException('Invalid image reference');
    }
    final client = _device(generation);
    try {
      final response = await client
          .send(http.Request('GET', _session.origin.resolve(path)))
          .timeout(const Duration(seconds: 15));
      final type = response.headers['content-type']
          ?.split(';')
          .first
          .toLowerCase();
      if (response.statusCode != 200 ||
          !const ['image/png', 'image/jpeg'].contains(type)) {
        await response.stream.listen(null).cancel();
        throw const FormatException('Invalid image response');
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response.stream.timeout(
        const Duration(seconds: 15),
      )) {
        if (bytes.length + chunk.length > 4 * 1024 * 1024) {
          throw const FormatException('Image too large');
        }
        bytes.add(chunk);
      }
      return bytes.takeBytes();
    } finally {
      client.close();
    }
  }

  @override
  void dispose() {
    _pairingClient.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final generation = _generation;
    return ProviderScope(
      // Riverpod overrides are fixed for the lifetime of a scope. A cold
      // start with a saved token changes the override set before any pairing.
      key: ValueKey((generation, _connected)),
      overrides: [
        if (_connected) ...[
          fogsProvider.overrideWith(() => _timeline(generation)),
          dailyNoteAvailableProvider.overrideWithValue(true),
          dailyNoteFogsProvider.overrideWith((ref) {
            final repository = D1FogRepository(
              client: _device(generation),
              origin: _session.origin,
            );
            ref.onDispose(repository.dispose);
            return repository.readDailyPage;
          }),
          weatherRepositoryProvider.overrideWith((ref) {
            final repository = WeatherRepository(
              client: _device(generation),
              origin: _session.origin,
            );
            ref.onDispose(repository.dispose);
            return repository;
          }),
          dropActivityRepositoryProvider.overrideWith((ref) {
            final repository = DropActivityRepository(
              client: _device(generation),
              origin: _session.origin,
            );
            ref.onDispose(repository.dispose);
            return repository;
          }),
          articlePreviewProvider.overrideWith((ref) {
            final repository = ArticlePreviewRepository(
              client: _device(generation),
              origin: _session.origin,
            );
            ref.onDispose(repository.dispose);
            return repository;
          }),
          ingestRepositoryProvider.overrideWith((ref) {
            final repository = IngestRepository(
              client: _device(generation),
              origin: _session.origin,
            );
            ref.onDispose(repository.dispose);
            return repository;
          }),
          mastodonOAuthRepositoryProvider.overrideWith((ref) {
            final repository = MastodonOAuthRepository(
              _session.origin,
              client: _device(generation),
              pairedDevice: true,
            );
            ref.onDispose(repository.dispose);
            return repository;
          }),
          dropsProvider.overrideWith(
            () => D1Drops(
              repository: D1DropRepository(
                client: _device(generation),
                origin: _session.origin,
              ),
            ),
          ),
          dropContextApiProvider.overrideWith(
            (ref) => BrowserContext(
              ref.watch(fogsProvider).value ?? [],
              ref.watch(dropsProvider).value ?? [],
            ),
          ),
          appUpdaterProvider.overrideWith((ref) {
            final updater = AppUpdateService(
              origin: _session.origin,
              device: _device(generation),
            );
            ref.onDispose(updater.dispose);
            return updater;
          }),
          nativeDeviceUiProvider.overrideWithValue(
            NativeDeviceUi(
              origin: _session.origin,
              disconnect: () => _disconnect(generation),
              loadImage: (path) => _loadFogImage(path, generation),
              changeServer: _changeServer,
            ),
          ),
        ],
      ],
      child: MyApp(
        home: _checking
            ? const Scaffold(body: Center(child: CircularProgressIndicator()))
            : _current == null
            ? ServerHome(
                initial: _editing,
                check: (origin) => checkServer(origin, _pairingClient),
                onChosen: _chooseServer,
              )
            : _connected
            ? const HomeLayout()
            : _PairHome(
                origin: _session.origin,
                onPair: _pair,
                onRetry: _restore,
                onChangeServer: _changeServer,
                storageError: _storageError,
              ),
      ),
    );
  }
}

bool _ja(BuildContext context) =>
    Localizations.localeOf(context).languageCode == 'ja';

class _PairHome extends StatefulWidget {
  const _PairHome({
    required this.origin,
    required this.onPair,
    required this.onRetry,
    required this.onChangeServer,
    required this.storageError,
  });

  final Uri origin;
  final Future<void> Function(String) onPair;
  final VoidCallback onRetry;
  final VoidCallback onChangeServer;
  final bool storageError;

  @override
  State<_PairHome> createState() => _PairHomeState();
}

class _PairHomeState extends State<_PairHome> {
  final _code = TextEditingController();
  bool _busy = false;
  bool _failed = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      await widget.onPair(_code.text.trim());
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ja = _ja(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          isDogfoodOrigin(widget.origin) ? 'Fogdrop Dogfood' : 'Fogdrop',
        ),
      ),
      body: SafeArea(
        child: Center(
          child: SizedBox(
            width: 440,
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(AppSpace.xl),
              children: [
                Text(
                  ja
                      ? '接続先のWeb版の設定で接続コードを発行してください。'
                      : 'Generate a connection code in the settings of the matching Web app.',
                ),
                const SizedBox(height: AppSpace.sm),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        serverLabel(widget.origin),
                        key: const ValueKey('pair-server'),
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    TextButton(
                      onPressed: _busy ? null : widget.onChangeServer,
                      child: Text(ja ? '接続先を変える' : 'Change server'),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpace.md),
                if (widget.storageError) ...[
                  Text(
                    ja
                        ? '安全な保存領域を開けませんでした。'
                        : 'Secure storage could not be opened.',
                  ),
                  OutlinedButton(
                    onPressed: widget.onRetry,
                    child: Text(ja ? '再試行' : 'Retry'),
                  ),
                ] else ...[
                  TextField(
                    controller: _code,
                    enabled: !_busy,
                    obscureText: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: InputDecoration(
                      labelText: ja ? '接続コード' : 'Connection code',
                    ),
                    onSubmitted: (_) => _connect(),
                  ),
                  const SizedBox(height: AppSpace.md),
                  FilledButton(
                    onPressed: _busy ? null : _connect,
                    child: Text(ja ? '接続' : 'Connect'),
                  ),
                  if (_failed)
                    Text(
                      ja
                          ? '接続できませんでした。新しいコードでお試しください。'
                          : 'Could not connect. Try a new connection code.',
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The first screen of an app with no server yet (#146), and the screen for
/// changing it. It checks that the address is a Fogdrop Worker that accepts
/// app connections before going on to pairing.
class ServerHome extends StatefulWidget {
  const ServerHome({
    super.key,
    required this.check,
    required this.onChosen,
    this.initial,
  });

  final Future<ServerCheck> Function(Uri origin) check;
  final Future<void> Function(Uri origin) onChosen;

  /// The address to start from, when changing an existing one.
  final Uri? initial;

  @override
  State<ServerHome> createState() => _ServerHomeState();
}

class _ServerHomeState extends State<ServerHome> {
  late final _address = TextEditingController(
    text: widget.initial?.toString() ?? '',
  );
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  Future<void> _next() async {
    if (_busy) return;
    final ja = _ja(context);
    final origin = parseServerOrigin(_address.text);
    if (origin == null) {
      setState(
        () => _error = ja
            ? 'https:// で始まるサーバーの URL を入れてください（パスは付けません）。'
            : 'Enter the server URL starting with https:// (with no path).',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await widget.check(origin);
    if (!mounted) return;
    if (result != ServerCheck.ok) {
      setState(() {
        _busy = false;
        _error = switch (result) {
          ServerCheck.unreachable =>
            ja
                ? 'サーバーにつながりませんでした。URL とネットの接続を確かめてください。'
                : 'Could not reach the server. Check the URL and your connection.',
          ServerCheck.notFogdrop =>
            ja
                ? 'この URL は Fogdrop のサーバーではないようです。'
                : 'This URL does not look like a Fogdrop server.',
          ServerCheck.noAppConnections =>
            ja
                ? 'このサーバーは、まだアプリからの接続を受け付けていません。セルフホストの手順を確かめてください。'
                : 'This server does not accept app connections yet. Check the self-hosting guide.',
          ServerCheck.ok => null,
        };
      });
      return;
    }
    try {
      await widget.onChosen(origin);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ja = _ja(context);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Fogdrop')),
      body: SafeArea(
        child: Center(
          child: SizedBox(
            width: 440,
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(AppSpace.xl),
              children: [
                Text(
                  ja ? '接続するサーバー' : 'Connect to your server',
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(height: AppSpace.sm),
                Text(
                  ja
                      ? 'Fogdrop の Worker の URL を入れてください。Web 版を開いている URL と同じです。'
                      : 'Enter the URL of your Fogdrop Worker. It is the same URL you open the Web app at.',
                ),
                const SizedBox(height: AppSpace.lg),
                TextField(
                  key: const ValueKey('server-url'),
                  controller: _address,
                  enabled: !_busy,
                  autocorrect: false,
                  enableSuggestions: false,
                  keyboardType: TextInputType.url,
                  textInputAction: TextInputAction.go,
                  decoration: InputDecoration(
                    labelText: ja ? 'サーバーの URL' : 'Server URL',
                    hintText: 'https://fogdrop.example.com',
                    errorText: _error,
                    errorMaxLines: 3,
                  ),
                  onSubmitted: (_) => _next(),
                ),
                const SizedBox(height: AppSpace.md),
                FilledButton(
                  onPressed: _busy ? null : _next,
                  child: _busy
                      ? const SizedBox.square(
                          dimension: AppSpace.lg,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(ja ? '次へ' : 'Next'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
