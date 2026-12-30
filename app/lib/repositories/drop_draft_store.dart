import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// A local recovery copy, not a write to the Drop repository.
typedef DropDraft = ({
  String title,
  String body,
  String? baseVersion,
  int? createdAt,
});

class DropDraftStore {
  DropDraftStore._(this._preferences);

  final SharedPreferences _preferences;

  static Future<DropDraftStore> open() async =>
      DropDraftStore._(await SharedPreferences.getInstance());

  static String key({
    required bool remote,
    String? dropId,
    String? initialTitle,
  }) =>
      'drop_draft_v1.${jsonEncode([
        remote ? 'remote' : 'local',
        if (dropId != null) ...['existing', dropId] else ...['new', initialTitle],
      ])}';

  DropDraft? read(String key) {
    final stored = _preferences.getString(key);
    if (stored == null) return null;
    try {
      final value = jsonDecode(stored);
      if (value case {
        'title': final String title,
        'body': final String body,
        'baseVersion': final String? baseVersion,
        'createdAt': final int? createdAt,
      }) {
        return (
          title: title,
          body: body,
          baseVersion: baseVersion,
          createdAt: createdAt,
        );
      }
    } on FormatException {
      // An unreadable draft must not stop the Drop from opening.
    }
    return null;
  }

  Future<void> write(String key, DropDraft draft) async {
    final ok = await _preferences.setString(
      key,
      jsonEncode({
        'title': draft.title,
        'body': draft.body,
        'baseVersion': draft.baseVersion,
        'createdAt': draft.createdAt,
      }),
    );
    if (!ok) throw StateError('Drop draft could not be stored');
  }

  Future<void> clear(String key) async {
    final ok = await _preferences.remove(key);
    if (!ok) throw StateError('Drop draft could not be cleared');
  }
}
