import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../repositories/weather_repository.dart';

final weatherRepositoryProvider = Provider<WeatherRepository?>((_) => null);

final weatherSettingsProvider = FutureProvider.autoDispose<WeatherSettings?>(
  (ref) => ref.watch(weatherRepositoryProvider)?.settings(),
  retry: (_, _) => null,
);

final weatherMonthProvider = FutureProvider.autoDispose
    .family<List<WeatherEntry>, String>((ref, month) async {
      final api = ref.watch(weatherRepositoryProvider);
      final settings = await ref.watch(weatherSettingsProvider.future);
      if (api == null || settings?.enabled != true) return const [];
      return api.readMonth(month);
    }, retry: (_, _) => null);

String weatherMonth(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-${day.month.toString().padLeft(2, '0')}';

final weatherDayProvider = FutureProvider.autoDispose
    .family<WeatherEntry?, String>((ref, day) async {
      final api = ref.watch(weatherRepositoryProvider);
      final settings = await ref.watch(weatherSettingsProvider.future);
      if (api == null || settings?.enabled != true) return null;
      final entry = await api.readOrFetchDay(day);
      // A past day's weather does not change. Keep it for this session, so a
      // date scrolled back into view shows its card at once instead of
      // asking again and growing the card mid-scroll. Today's may still move.
      if (day.compareTo(weatherToday()) < 0) ref.keepAlive();
      return entry;
    }, retry: (_, _) => null);

String weatherDateKey(DateTime day) =>
    '${weatherMonth(day)}-${day.day.toString().padLeft(2, '0')}';

String weatherToday() =>
    weatherDateKey(DateTime.now().toUtc().add(const Duration(hours: 9)));
