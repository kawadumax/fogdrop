import 'dart:convert';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../../deployment/deployment_origins.dart'
    show dogfoodOrigin, previewOrigin;
import '../../deployment/server_origin.dart';

const _web = previewOrigin;
const _dogfood = dogfoodOrigin;
const _native = String.fromEnvironment('FOGDROP_ANDROID_PREVIEW_ORIGIN');
bool _known(String web) =>
    (_web != '' && web == _web) || (_dogfood != '' && web == _dogfood);

/// Where a code issued by the Worker at [web] may send the Android app. The
/// preview keeps its isolated path during the single-Worker rollout.
Set<String> _pairingOrigins(String web) => {
  '$web/device',
  if (_web != '' && web == _web && _native != '') _native,
};

bool _ja(BuildContext context) =>
    Localizations.localeOf(context).languageCode == 'ja';

/// Shown on the Web app only. A self-hosted Worker shows it once it says that
/// it accepts app connections (#146).
bool get androidPairingPreviewVisible => kIsWeb;

Future<bool>? _available;

Future<bool> _checkAvailable() async {
  final web = Uri.base.origin;
  if (_known(web)) return true;
  final origin = parseServerOrigin(web);
  if (origin == null) return false;
  final client = http.Client();
  try {
    return await checkServer(origin, client) == ServerCheck.ok;
  } finally {
    client.close();
  }
}

class AndroidPairingPreviewTile extends StatelessWidget {
  const AndroidPairingPreviewTile({super.key});

  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
    future: _available ??= _checkAvailable(),
    builder: (context, snapshot) {
      if (snapshot.data != true) return const SizedBox.shrink();
      final ja = _ja(context);
      final web = Uri.base.origin;
      return ListTile(
        leading: const Icon(Icons.phone_android),
        title: Text(ja ? 'Androidを接続' : 'Connect Android'),
        subtitle: Text(
          web == _web && _web != ''
              ? (ja
                    ? 'テスト用DBに接続するコードを発行します。'
                    : 'Issue a code that connects to the test database.')
              : web == _dogfood && _dogfood != ''
              ? (ja
                    ? 'ドッグフード版に接続するコードを発行します。'
                    : 'Issue a code that connects to the dogfood build.')
              : (ja
                    ? 'このサーバーに接続するコードを発行します。'
                    : 'Issue a code that connects an Android device to this server.'),
        ),
        onTap: () => showDialog<void>(
          context: context,
          builder: (_) => const _PairingDialog(),
        ),
      );
    },
  );
}

class _PairingDialog extends StatefulWidget {
  const _PairingDialog();
  @override
  State<_PairingDialog> createState() => _PairingDialogState();
}

class _PairingDialogState extends State<_PairingDialog> {
  final _client = http.Client();
  String? _code, _notice;
  bool _busy = false;
  List<String> _devices = [];

  @override
  void initState() {
    super.initState();
    _run(_read);
  }

  @override
  void dispose() {
    _client.close();
    super.dispose();
  }

  Future<http.Response> _request(String verb, [String? device]) async {
    final uri = Uri.base.resolve(
      '/api/v1/devices${device == null ? '' : '/$device'}',
    );
    if (uri.origin != Uri.base.origin) {
      throw StateError('Unexpected Web origin');
    }
    final req = http.Request(verb, uri)..followRedirects = false;
    return (() async => http.Response.fromStream(
      await _client.send(req),
    ))().timeout(const Duration(seconds: 15));
  }

  Future<void> _read() async {
    final response = await _request('GET');
    if (response.statusCode != 200) throw StateError('Unavailable');
    final value = jsonDecode(response.body) as Map;
    final safe = RegExp(r'^[a-zA-Z0-9_-]{1,80}$');
    _devices = (value['devices'] as List)
        .map((e) => e['id'] as String)
        .where(safe.hasMatch)
        .toList();
  }

  Future<void> _issue() async {
    _code = null;
    final response = await _request('POST');
    if (response.statusCode != 201) throw StateError('Unavailable');
    final value = jsonDecode(response.body) as Map;
    final code = value['code'];
    if (!_pairingOrigins(Uri.base.origin).contains(value['origin']) ||
        code is! String ||
        !RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(code)) {
      throw StateError('Unexpected device environment');
    }
    _code = code;
    await _read();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    final ja = _ja(context);
    setState(() {
      _busy = true;
      _notice = null;
    });
    try {
      await action();
    } catch (_) {
      _notice = ja
          ? '接続の管理ができませんでした。Web版のログイン状態を確認してください。'
          : 'Could not manage connections. Check that you are signed in to the Web app.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ja = _ja(context);
    return AlertDialog(
      title: Text(ja ? 'Android端末の接続' : 'Android devices'),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                ja
                    ? 'コードは1回限り、発行から5分間有効です。'
                    : 'A code works once, for 5 minutes after it is issued.',
              ),
              Text(
                ja
                    ? 'コードはFogdropのAndroidアプリにだけ入力してください。'
                    : 'Enter the code only in the Fogdrop Android app.',
              ),
              if (_busy) const LinearProgressIndicator(),
              if (_notice != null) Text(_notice!),
              if (_code != null) ...[
                SelectableText(_code!),
                TextButton(
                  onPressed: () async {
                    final code = _code;
                    if (code == null) return;
                    await Clipboard.setData(ClipboardData(text: code));
                    if (mounted) {
                      setState(() => _notice = ja ? 'コピーしました。' : 'Copied.');
                    }
                  },
                  child: Text(ja ? 'コードをコピー' : 'Copy code'),
                ),
              ],
              for (final id in _devices)
                ListTile(
                  title: Text(
                    '${ja ? '接続' : 'Connection'} …${id.substring(id.length > 8 ? id.length - 8 : 0)}',
                  ),
                  trailing: TextButton(
                    onPressed: _busy
                        ? null
                        : () async {
                            final confirmed = await showDialog<bool>(
                              context: context,
                              builder: (dialog) => AlertDialog(
                                title: Text(
                                  ja
                                      ? 'この接続を解除しますか？'
                                      : 'Remove this connection?',
                                ),
                                content: Text(
                                  ja
                                      ? 'この端末のコードとトークンは使えなくなります。'
                                      : 'The code and token of this device will stop working.',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.pop(dialog, false),
                                    child: Text(ja ? '戻る' : 'Back'),
                                  ),
                                  FilledButton(
                                    onPressed: () =>
                                        Navigator.pop(dialog, true),
                                    child: Text(ja ? '解除する' : 'Remove'),
                                  ),
                                ],
                              ),
                            );
                            if (!mounted || confirmed != true) return;
                            await _run(() async {
                              final response = await _request('DELETE', id);
                              if (response.statusCode != 204) {
                                throw StateError('Unavailable');
                              }
                              _code = null;
                              await _read();
                            });
                          },
                    child: Text(ja ? '解除' : 'Remove'),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(ja ? '閉じる' : 'Close'),
        ),
        FilledButton(
          onPressed: _busy ? null : () => _run(_issue),
          child: Text(ja ? '接続コードを発行' : 'Issue code'),
        ),
      ],
    );
  }
}
