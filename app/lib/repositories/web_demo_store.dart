import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Browser-only storage shared by local Drops and the standalone demo.
class WebDemoStore {
  WebDemoStore(this.prefs);
  final SharedPreferences prefs;
  static const fogs = 'fogdrop.shell.v1.fogs';
  static const drops = 'fogdrop.shell.v1.drops';
  String newId() => DateTime.now().microsecondsSinceEpoch.toString();
  List<Map<String, dynamic>> read(String key) {
    final raw = prefs.getString(key);
    if (raw == null) return [];
    return (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
  }

  Future<void> write(String key, List<Map<String, dynamic>> rows) async {
    if (!await prefs.setString(key, jsonEncode(rows))) {
      throw StateError('ブラウザに保存できませんでした');
    }
  }

  Future<void> remove(String key, String id) =>
      write(key, read(key)..removeWhere((row) => row['id'] == id));

  Future<void> update(
    String key,
    String id,
    Map<String, dynamic> changes,
  ) async {
    final rows = read(key);
    final at = rows.indexWhere((row) => row['id'] == id);
    if (at < 0) throw StateError('項目が見つかりません');
    rows[at] = {...rows[at], ...changes};
    await write(key, rows);
  }
}
