import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/providers/theme_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('ThemeModeNotifier initial state is system', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final themeMode = container.read(themeModeProvider);
    expect(themeMode, ThemeMode.system);
  });

  test(
    'ThemeModeNotifier changes theme and persists to SharedPreferences',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      // Initial state is system, set to dark
      await container
          .read(themeModeProvider.notifier)
          .setThemeMode(ThemeMode.dark);

      expect(container.read(themeModeProvider), ThemeMode.dark);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('theme_mode'), 'dark');
    },
  );

  test(
    'ThemeModeNotifier load string from SharedPreferences correctly',
    () async {
      SharedPreferences.setMockInitialValues({'theme_mode': 'light'});
      final container = ProviderContainer();
      addTearDown(container.dispose);

      // Load method should read 'light' from mock
      await container.read(themeModeProvider.notifier).load();
      expect(container.read(themeModeProvider), ThemeMode.light);
    },
  );

  test(
    'ThemeModeNotifier handles unknown string from SharedPreferences',
    () async {
      SharedPreferences.setMockInitialValues({'theme_mode': 'unknown_theme'});
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await container.read(themeModeProvider.notifier).load();
      // Falls back to system when string is unmatched
      expect(container.read(themeModeProvider), ThemeMode.system);
    },
  );
}
