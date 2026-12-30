import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/link.dart';

import '../../l10n/app_localizations.dart';
import '../../providers/weather_provider.dart';
import '../../repositories/weather_repository.dart';
import '../../theme/design_tokens.dart';
import 'card_copy.dart';
import 'settings_section.dart';
import 'timeline_card.dart';
import 'timeline_card_time.dart';

class WeatherPluginSettings extends ConsumerStatefulWidget {
  const WeatherPluginSettings({super.key});

  @override
  ConsumerState<WeatherPluginSettings> createState() =>
      _WeatherPluginSettingsState();
}

class _WeatherPluginSettingsState extends ConsumerState<WeatherPluginSettings> {
  bool _saving = false;

  void _notice(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> _configure(String? region, bool enabled) async {
    final api = ref.read(weatherRepositoryProvider);
    if (_saving || api == null) return;
    final l10n = AppLocalizations.of(context)!;
    setState(() => _saving = true);
    var saved = false;
    try {
      await api.configure(region: region, enabled: enabled);
      saved = true;
      if (!mounted) return;
      ref.invalidate(weatherSettingsProvider);
      ref.invalidate(weatherMonthProvider);
      ref.invalidate(weatherDayProvider);
      if (enabled) {
        await ref.read(weatherDayProvider(weatherToday()).future);
      }
    } catch (_) {
      _notice(saved ? l10n.weatherRefreshFailed : l10n.weatherSaveFailed);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _choose(WeatherSettings settings, {required bool enable}) async {
    final l10n = AppLocalizations.of(context)!;
    final language = Localizations.localeOf(context).languageCode;
    final chosen = await showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: Text(l10n.weatherChooseRegion),
        children: [
          for (final region in settings.regions)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogContext, region.id),
              child: Text(region.label(language)),
            ),
        ],
      ),
    );
    if (chosen != null && mounted) await _configure(chosen, enable);
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(weatherRepositoryProvider) == null)
      return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context)!;
    final language = Localizations.localeOf(context).languageCode;
    return ref
        .watch(weatherSettingsProvider)
        .when(
          skipLoadingOnRefresh: false,
          loading: () => const LinearProgressIndicator(),
          error: (_, _) => ListTile(
            leading: const Icon(Icons.cloud_outlined),
            title: Text(l10n.weatherPluginTitle),
            subtitle: Text(l10n.weatherSaveFailed),
            trailing: IconButton(
              tooltip: MaterialLocalizations.of(
                context,
              ).refreshIndicatorSemanticLabel,
              onPressed: () => ref.invalidate(weatherSettingsProvider),
              icon: const Icon(Icons.refresh),
            ),
          ),
          data: (settings) {
            if (settings == null) return const SizedBox.shrink();
            final current = settings.regions
                .where((r) => r.id == settings.region)
                .firstOrNull;
            return Column(
              children: [
                SwitchListTile.adaptive(
                  key: const ValueKey('official-plugin-weather'),
                  secondary: const Icon(Icons.cloud_outlined),
                  title: Text(l10n.weatherPluginTitle),
                  subtitle: Text(l10n.weatherPluginDescription),
                  value: settings.enabled,
                  onChanged: _saving
                      ? null
                      : (enabled) {
                          if (enabled && current == null) {
                            _choose(settings, enable: true);
                          } else {
                            _configure(current?.id, enabled);
                          }
                        },
                ),
                if (current != null)
                  SettingsSubTile(
                    title: Text(l10n.weatherChooseRegion),
                    subtitle: Text(current.label(language)),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _saving
                        ? null
                        : () => _choose(settings, enable: settings.enabled),
                  ),
              ],
            );
          },
        );
  }
}

/// Lazy fetch for a date on screen whose month has no saved card.
class MissingWeatherCard extends ConsumerWidget {
  const MissingWeatherCard({super.key, required this.day});
  final DateTime day;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(weatherSettingsProvider).asData?.value;
    final dayKey = weatherDateKey(day);
    if (settings?.enabled != true || dayKey.compareTo(weatherToday()) >= 0) {
      return const SizedBox.shrink();
    }
    final savedMonth = ref
        .watch(weatherMonthProvider(weatherMonth(day)))
        .asData
        ?.value;
    if (savedMonth == null ||
        savedMonth.any((item) => weatherDateKey(item.day) == dayKey)) {
      return const SizedBox.shrink();
    }
    final weather = ref.watch(weatherDayProvider(dayKey)).value;
    return weather == null
        ? const SizedBox.shrink()
        : WeatherSourceCard(entry: weather);
  }
}

enum _WeatherKind {
  clear,
  partlyCloudy,
  cloudy,
  fog,
  rain,
  snow,
  storm,
  unknown;

  static _WeatherKind fromCode(int code) => switch (code) {
    0 => clear,
    1 || 2 => partlyCloudy,
    3 => cloudy,
    45 || 48 => fog,
    71 || 73 || 75 || 77 || 85 || 86 => snow,
    95 || 96 || 99 => storm,
    51 ||
    53 ||
    55 ||
    56 ||
    57 ||
    61 ||
    63 ||
    65 ||
    66 ||
    67 ||
    80 ||
    81 ||
    82 => rain,
    _ => unknown,
  };

  String title(AppLocalizations l10n) => switch (this) {
    clear => l10n.weatherClear,
    partlyCloudy => l10n.weatherPartlyCloudy,
    cloudy => l10n.weatherCloudy,
    fog => l10n.weatherFog,
    rain => l10n.weatherRain,
    snow => l10n.weatherSnow,
    storm => l10n.weatherStorm,
    unknown => l10n.weatherOther,
  };

  IconData? get icon => switch (this) {
    clear => Icons.wb_sunny_outlined,
    partlyCloudy => Icons.wb_cloudy_outlined,
    cloudy => Icons.cloud_outlined,
    fog => Icons.foggy,
    snow => Icons.ac_unit,
    storm => Icons.thunderstorm_outlined,
    unknown => Icons.cloud_queue_outlined,
    rain => null,
  };

  (Color, Color) colors(ColorScheme colors) => switch (this) {
    clear ||
    partlyCloudy => (colors.tertiaryContainer, colors.onTertiaryContainer),
    rain ||
    storm ||
    snow => (colors.primaryContainer, colors.onPrimaryContainer),
    _ => (colors.surfaceContainerHighest, colors.onSurfaceVariant),
  };
}

class _WeatherMark extends StatelessWidget {
  const _WeatherMark(this.kind);
  final _WeatherKind kind;

  @override
  Widget build(BuildContext context) {
    final (background, foreground) = kind.colors(Theme.of(context).colorScheme);
    final icon = kind.icon;
    return ExcludeSemantics(
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: AppRadius.cardAll,
          color: background,
        ),
        child: SizedBox.square(
          dimension: 44,
          child: Center(
            child: icon == null
                ? CustomPaint(
                    key: const ValueKey('weather-rain-mark'),
                    size: const Size.square(30),
                    painter: _RainCloudPainter(foreground),
                  )
                : Icon(icon, size: 28, color: foreground),
          ),
        ),
      ),
    );
  }
}

/// Material rain alternatives are often dots or a lone drop. A distinct cloud
/// plus slanted rain strokes remains legible at the size of a timeline card.
class _RainCloudPainter extends CustomPainter {
  const _RainCloudPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 30, size.height / 30);
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 1.8;
    final cloud = Path()
      ..moveTo(22.9, 18.1)
      ..cubicTo(26.2, 18.1, 27.4, 15.5, 26.8, 13.1)
      ..cubicTo(26.3, 10.7, 24.2, 9.4, 22.0, 9.8)
      ..cubicTo(21.0, 6.2, 17.8, 4.7, 14.5, 5.7)
      ..cubicTo(12.4, 6.3, 10.7, 8.0, 10.1, 10.2)
      ..cubicTo(7.2, 9.5, 4.1, 11.1, 4.0, 14.1)
      ..cubicTo(3.9, 16.5, 5.6, 18.1, 8.1, 18.1)
      ..close();
    canvas.drawPath(cloud, stroke);
    for (final x in [10.0, 15.5, 21.0]) {
      canvas.drawLine(Offset(x, 21.6), Offset(x - 2.7, 26.1), stroke);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_RainCloudPainter oldDelegate) =>
      color != oldDelegate.color;
}

/// A weather card as one line of text. The card shows its date only in the
/// day divider above it, so the copied line adds the date.
String weatherCardText(WeatherEntry entry, AppLocalizations l10n) {
  final language = l10n.localeName.split('_').first;
  return l10n.weatherCopyLine(
    DateFormat.yMMMd(l10n.localeName).format(entry.day),
    entry.region.label(language),
    _WeatherKind.fromCode(entry.code).title(l10n),
    l10n.weatherTemperatures(entry.high.round(), entry.low.round()),
    entry.estimate ? l10n.weatherEstimate : l10n.weatherForecast,
  );
}

class WeatherSourceCard extends StatelessWidget {
  const WeatherSourceCard({super.key, required this.entry});
  final WeatherEntry entry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final language = Localizations.localeOf(context).languageCode;
    final kind = _WeatherKind.fromCode(entry.code);
    final colors = context.appColors;
    return TimelineCard(
      external: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TimelineCardHeader(
            icon: Icons.wb_cloudy_outlined,
            label: l10n.weatherCardLabel(
              entry.region.label(language),
              entry.estimate ? l10n.weatherEstimate : l10n.weatherForecast,
            ),
            trailing: [
              Link(
                uri: Uri.https('open-meteo.com'),
                target: LinkTarget.blank,
                // A plain tappable label, not a TextButton: a button's
                // states and theme lookups made every weather card that
                // scrolled in slower to build.
                builder: (_, follow) => Semantics(
                  link: true,
                  child: InkResponse(
                    onTap: follow,
                    radius: timelineCardHeaderHeight / 2,
                    child: SizedBox(
                      height: timelineCardHeaderHeight,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpace.sm,
                        ),
                        child: Center(
                          child: Text(
                            'Open-Meteo',
                            style: Theme.of(context).textTheme.labelSmall
                                ?.merge(AppText.caption)
                                .copyWith(color: colors.textSecondary),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              // The Open-Meteo credit stays in view; the menu sits after it.
              CardCopyMenu(text: () => weatherCardText(entry, l10n)),
            ],
          ),
          Row(
            children: [
              _WeatherMark(kind),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: Wrap(
                  spacing: AppSpace.lg,
                  runSpacing: AppSpace.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      kind.title(l10n),
                      style: AppText.body.copyWith(
                        color: colors.text,
                        fontWeight: AppWeight.medium,
                      ),
                    ),
                    Text(
                      l10n.weatherTemperatures(
                        entry.high.round(),
                        entry.low.round(),
                      ),
                      style: AppText.body.copyWith(color: colors.textSecondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
