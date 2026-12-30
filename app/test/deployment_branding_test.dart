import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/deployment/deployment_branding.dart';
import 'package:fogdrop/l10n/app_localizations.dart';

void main() {
  test('known preview and dogfood hostnames have independent branding', () {
    final cases = {
      'https://preview.example.com/': DeploymentBranding.preview,
      'https://dogfood.example.com/': DeploymentBranding.dogfood,
      'https://dogfood.example.com.evil.example/': DeploymentBranding.normal,
      'http://localhost:8080/?edition=preview': DeploymentBranding.normal,
      'https://custom.example/': DeploymentBranding.normal,
    };
    for (final entry in cases.entries) {
      expect(
        DeploymentBranding.fromUri(
          Uri.parse(entry.key),
          previewHost: 'preview.example.com',
          dogfoodHost: 'dogfood.example.com',
        ),
        entry.value,
      );
    }
    // Without build-time origins every host looks normal.
    expect(
      DeploymentBranding.fromUri(Uri.parse('https://dogfood.example.com/')),
      DeploymentBranding.normal,
    );
    expect(DeploymentBranding.preview.webTitle, 'Fogdrop Preview');
    expect(DeploymentBranding.dogfood.webTitle, 'dogdrop');
  });

  testWidgets(
    'the installed web app has an edition label even without a URL bar',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 720);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);

      Widget shell(DeploymentBranding branding) => MaterialApp(
        locale: const Locale('ja'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        title: branding.webTitle,
        builder: (_, child) =>
            DeploymentBanner(branding: branding, child: child!),
        home: const Scaffold(body: Text('Timeline')),
      );

      final banner = find.byKey(const ValueKey('deployment-banner'));
      await t.pumpWidget(shell(DeploymentBranding.preview));
      await t.pumpAndSettle();
      expect(find.text('Fogdrop プレビュー版'), findsOneWidget);
      expect(t.getSize(banner).height, lessThan(44));
      expect(find.text('Timeline'), findsOneWidget);
      await t.pumpWidget(shell(DeploymentBranding.dogfood));
      await t.pumpAndSettle();
      expect(find.text('dogdrop'), findsOneWidget);
      expect(find.text('Fogdrop プレビュー版'), findsNothing);
      await t.pumpWidget(shell(DeploymentBranding.normal));
      await t.pumpAndSettle();
      expect(banner, findsNothing);
      expect(t.takeException(), isNull);
    },
  );
}
