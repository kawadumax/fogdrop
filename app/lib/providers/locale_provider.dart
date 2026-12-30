import 'package:flutter/material.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shared_preferences/shared_preferences.dart';

part 'locale_provider.g.dart';

@riverpod
class LocaleNotifier extends _$LocaleNotifier {
  @override
  Locale? build() {
    // Initial load happens synchronously since we pre-load SharedPreferences if possible,
    // or we treat `null` as system default initially until fetch completes.
    loadLocale();
    return null; // null means System Default
  }

  Future<void> loadLocale() async {
    final prefs = await SharedPreferences.getInstance();
    final languageCode = prefs.getString('language_code');
    if (languageCode != null) {
      try {
        state = Locale(languageCode);
      } catch (_) {
        // Ignored if it throws when Provider is disposed during the async SharedPreferences call
      }
    }
  }

  Future<void> setLocale(Locale? locale) async {
    final prefs = await SharedPreferences.getInstance();
    if (locale == null) {
      await prefs.remove('language_code');
    } else {
      await prefs.setString('language_code', locale.languageCode);
    }
    state = locale;
  }
}
