import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fogdrop/providers/theme_provider.dart';
import 'package:fogdrop/ui/layouts/home_layout.dart';
import 'package:fogdrop/providers/locale_provider.dart';
import 'package:fogdrop/l10n/app_localizations.dart';
import 'package:fogdrop/theme/app_typography.dart';
import 'package:fogdrop/theme/app_palette.dart';
import 'package:fogdrop/deployment/deployment_branding.dart';

class MyApp extends ConsumerStatefulWidget {
  const MyApp({super.key, this.onDispose, this.home});
  final VoidCallback? onDispose;
  final Widget? home;

  @override
  ConsumerState<MyApp> createState() => _MyAppState();
}

class _MyAppState extends ConsumerState<MyApp> {
  @override
  void initState() {
    super.initState();
    ref.read(themeModeProvider.notifier).load();
    ref.read(appPaletteProvider.notifier).load();
  }

  @override
  void dispose() {
    widget.onDispose?.call();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = ref.watch(themeModeProvider);
    final palette = ref.watch(appPaletteProvider);
    final currentLocale = ref.watch(localeProvider);

    final branding = DeploymentBranding.fromUri(Uri.base);
    return MaterialApp(
      title: branding.webTitle,
      themeMode: themeMode,
      builder: (context, child) => buildAppTypography(
        context,
        DeploymentBanner(
          branding: branding,
          child: child ?? const SizedBox.shrink(),
        ),
      ),
      locale: currentLocale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      theme: buildAppTheme(palette, Brightness.light),
      darkTheme: buildAppTheme(palette, Brightness.dark),
      home: widget.home ?? const HomeLayout(),
    );
  }
}
