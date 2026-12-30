import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/providers/locale_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('LocaleNotifier initial state is null (System Default) when empty', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final locale = container.read(localeProvider);
    expect(locale, null);
  });

  test(
    'LocaleNotifier changes locale and persists to SharedPreferences',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      // Initial state is null, set to 'ja'
      await container
          .read(localeProvider.notifier)
          .setLocale(const Locale('ja'));

      expect(container.read(localeProvider), const Locale('ja'));

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('language_code'), 'ja');
    },
  );

  test('LocaleNotifier loads string from SharedPreferences correctly', () async {
    SharedPreferences.setMockInitialValues({'language_code': 'en'});
    final container = ProviderContainer();
    addTearDown(container.dispose);

    // Initial read will trigger the asynchronous _loadLocale in the background.
    // However, build() is synchronous and returns null initially, then it updates state.
    // Wait for the async load to complete.
    await container.read(localeProvider.notifier).loadLocale();

    expect(container.read(localeProvider), const Locale('en'));
  });

  test(
    'LocaleNotifier setLocale(null) removes language from SharedPreferences',
    () async {
      SharedPreferences.setMockInitialValues({'language_code': 'ja'});
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await container.read(localeProvider.notifier).loadLocale();
      expect(container.read(localeProvider), const Locale('ja'));

      // Set to system default (null)
      await container.read(localeProvider.notifier).setLocale(null);

      expect(container.read(localeProvider), null);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('language_code'), isFalse);
    },
  );
}
