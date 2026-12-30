import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../editor/fog_article.dart';

/// Text another Android app sent through the share menu.
///
/// [launch] is true when the share opened Fogdrop, so the app can go back to
/// the sending app once the Fog is posted.
typedef IncomingShare = ({String? text, String? subject, bool launch});

/// What the composer opens with for a share: the shared words as the body,
/// and the first link as the article card (with the page title, if any).
typedef SharedDraft = ({String body, FogArticle? article});

/// Turns a share into a composer draft. Returns null when nothing usable came.
SharedDraft? sharedDraft(IncomingShare share) {
  final text = share.text?.trim() ?? '';
  final subject = share.subject?.trim();
  final link = FogArticle.linksIn(text).firstOrNull;
  final article = link == null
      ? null
      : FogArticle.fromUrl(link.url.toString(), title: subject);
  if (text.isNotEmpty) return (body: text, article: article);
  // Only a subject (some apps send the title alone): keep it as the text.
  if (subject != null && subject.isNotEmpty) {
    return (body: subject, article: null);
  }
  return null;
}

/// Android's side of the share menu (`fogdrop/share` in MainActivity).
/// Other platforms never receive anything.
class IncomingShares {
  IncomingShares._(this._channel, this._enabled) {
    if (_enabled) {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'available') _available.add(null);
      });
    }
  }

  static final instance = IncomingShares._(
    const MethodChannel('fogdrop/share'),
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android,
  );

  @visibleForTesting
  factory IncomingShares.forTesting(MethodChannel channel) =>
      IncomingShares._(channel, true);

  final MethodChannel _channel;
  final bool _enabled;
  final _available = StreamController<void>.broadcast();

  /// Fires when a share arrives while the app is already open; call [take].
  Stream<void> get available => _available.stream;

  /// The waiting share, handed over once. Null when there is none.
  Future<IncomingShare?> take() async {
    if (!_enabled) return null;
    final Map<Object?, Object?>? data;
    try {
      data = await _channel.invokeMapMethod<Object?, Object?>('take');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
    if (data == null) return null;
    final text = data['text'];
    final subject = data['subject'];
    return (
      text: text is String ? text : null,
      subject: subject is String ? subject : null,
      launch: data['launch'] == true,
    );
  }
}
