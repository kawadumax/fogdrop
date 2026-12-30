import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fogdrop/theme/app_palette.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _themeModeKey = 'theme_mode';

final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(
  ThemeModeNotifier.new,
);

class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => ThemeMode.system;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final value = prefs.getString(_themeModeKey);
    state = _fromString(value);
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    state = mode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_themeModeKey, mode.name);
  }

  ThemeMode _fromString(String? value) => switch (value) {
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    _ => ThemeMode.system,
  };
}

const _paletteKey = 'theme_palette';

final appPaletteProvider = NotifierProvider<AppPaletteNotifier, AppPalette>(
  AppPaletteNotifier.new,
);

class AppPaletteNotifier extends Notifier<AppPalette> {
  int _selectionChanges = 0;

  @override
  AppPalette build() => AppPalette.standard;

  Future<void> load() async {
    final revision = _selectionChanges;
    final prefs = await SharedPreferences.getInstance();
    if (ref.mounted && revision == _selectionChanges) {
      state = AppPalette.fromId(prefs.getString(_paletteKey));
    }
  }

  Future<void> setPalette(AppPalette palette) async {
    final revision = ++_selectionChanges;
    state = palette;
    final prefs = await SharedPreferences.getInstance();
    if (revision == _selectionChanges) {
      await prefs.setString(_paletteKey, palette.id);
    }
  }
}
