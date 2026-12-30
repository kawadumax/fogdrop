import 'package:flutter/material.dart';

import 'deployment_origins.dart';

/// Cosmetic labels only. Authentication and data routing remain server-side.
enum DeploymentBranding {
  normal('FogDrop', '', Color(0xFF132D46), Color(0xFFF0F8FF)),
  preview('Fogdrop Preview', 'プレビュー版', Color(0xFF563216), Color(0xFFFFEBD0)),
  dogfood('dogdrop', 'ドッグフード版', Color(0xFF123554), Color(0xFFE7F4FF));

  const DeploymentBranding(
    this.webTitle,
    this.japanese,
    this.background,
    this.foreground,
  );

  final String webTitle;
  final String japanese;
  final Color background;
  final Color foreground;

  /// [previewHost] and [dogfoodHost] default to the build-time origins.
  static DeploymentBranding fromUri(
    Uri origin, {
    String? previewHost,
    String? dogfoodHost,
  }) {
    final host = origin.host;
    if (host.isEmpty) return normal;
    if (host == (previewHost ?? hostOf(previewOrigin))) return preview;
    if (host == (dogfoodHost ?? hostOf(dogfoodOrigin))) return dogfood;
    return normal;
  }

  String label(Locale locale) => locale.languageCode == 'ja' && this == preview
      ? 'Fogdrop $japanese'
      : webTitle;
}

class DeploymentBanner extends StatelessWidget {
  const DeploymentBanner({
    super.key,
    required this.branding,
    required this.child,
  });
  final DeploymentBranding branding;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (branding == DeploymentBranding.normal) return child;
    return SafeArea(
      bottom: false,
      left: false,
      right: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            key: const ValueKey('deployment-banner'),
            color: branding.background,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Text(
                branding.label(Localizations.localeOf(context)),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: branding.foreground,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          Expanded(child: child),
        ],
      ),
    );
  }
}
