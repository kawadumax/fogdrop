import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/editor/stored_body.dart';
import 'package:fogdrop/l10n/app_localizations.dart';
import 'package:fogdrop/providers/drops_provider.dart';
import 'package:fogdrop/providers/fogs_provider.dart';
import 'package:fogdrop/providers/timeline_jump_provider.dart';
import 'package:fogdrop/models/drop_data.dart';
import 'package:fogdrop/models/timeline_item.dart';
import 'package:fogdrop/ui/components/fog_timeline.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _EmptyDrops extends DropsNotifier {
  @override
  List<DropData> build() => [];
}

final _newest = DateTime(2026, 12, 20);
const _days = 60;
const _emptyDay = 45;
const _perDay = 3;
const _pageDays = 10;

DateTime _dayAgo(int days) =>
    DateTime(_newest.year, _newest.month, _newest.day - days);

/// Three Fogs a day for [_days] days, newest first, with [_emptyDay] left out.
final _allFogs = [
  for (var day = 0; day < _days; day++)
    if (day != _emptyDay)
      for (var n = 0; n < _perDay; n++)
        TimelineItem(
          itemType: 'fog',
          fogId: 'fog-$day-$n',
          fogContent: StoredBody.encode('Fog $day-$n\n\nline\n\nline'),
          fogTags: const [],
          fogImageAttachmentIds: const [],
          createdAt: _dayAgo(
            day,
          ).add(Duration(hours: 12 - n)).millisecondsSinceEpoch,
        ),
];

/// Loads [_pageDays] days at a time, like the real paged Timeline.
class _PagedTimeline extends FogsNotifier {
  var _loaded = _pageDays * _perDay;
  int loads = 0;

  @override
  List<TimelineItem> build() => _allFogs.take(_loaded).toList();

  @override
  bool get canLoadMore => _loaded < _allFogs.length;

  @override
  Future<void> loadMore() async {
    if (!canLoadMore) return;
    loads++;
    await Future<void>.delayed(const Duration(milliseconds: 20));
    _loaded += _pageDays * _perDay;
    state = AsyncData(_allFogs.take(_loaded).toList());
  }
}

Future<ProviderContainer> _pumpTimeline(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 800);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        dropsProvider.overrideWith(_EmptyDrops.new),
        fogsProvider.overrideWith(_PagedTimeline.new),
      ],
      child: const MaterialApp(
        locale: Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: FogTimeline()),
      ),
    ),
  );
  // The Timeline waits for its sources before it shows the cards.
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 500));
  }
  return ProviderScope.containerOf(tester.element(find.byType(FogTimeline)));
}

/// Jumps and returns whether [note] was shown at some point on the way.
Future<bool> _jump(
  WidgetTester tester,
  ProviderContainer container,
  DateTime date, {
  String? note,
}) async {
  container.read(timelineJumpProvider.notifier).jumpToDate(date);
  var noted = false;
  for (var i = 0; i < 120; i++) {
    await tester.pump(const Duration(milliseconds: 50));
    if (note != null && find.textContaining(note).evaluate().isNotEmpty) {
      noted = true;
    }
  }
  return noted;
}

Finder _separator(DateTime day) => find.byWidgetPredicate(
  (widget) =>
      widget is DateSeparator &&
      widget.date.year == day.year &&
      widget.date.month == day.month &&
      widget.date.day == day.day,
);

/// The separator sits at the top of the list, not just somewhere on screen.
void _expectAtTop(WidgetTester tester, DateTime day) {
  final separator = _separator(day);
  expect(separator, findsOneWidget);
  final top = tester.getTopLeft(separator).dy;
  final list = tester.getRect(find.byType(ListView));
  expect(top, greaterThanOrEqualTo(list.top - 1));
  expect(top, lessThan(list.top + 40));
}

void main() {
  testWidgets('jumps to a loaded day that the list has not built yet', (
    tester,
  ) async {
    final container = await _pumpTimeline(tester);
    final day = _dayAgo(8);
    expect(_separator(day), findsNothing);

    await _jump(tester, container, day);

    _expectAtTop(tester, day);
    expect(find.byType(SnackBar), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('loads older pages to reach a day that is not loaded yet', (
    tester,
  ) async {
    final container = await _pumpTimeline(tester);
    final day = _dayAgo(37);

    await _jump(tester, container, day);

    _expectAtTop(tester, day);
    final timeline = container.read(fogsProvider.notifier) as _PagedTimeline;
    // Only as many pages as the day needs, plus the one after it.
    expect(timeline.loads, 3);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a day with nothing goes to the nearest earlier day', (
    tester,
  ) async {
    final container = await _pumpTimeline(tester);

    final noted = await _jump(
      tester,
      container,
      _dayAgo(_emptyDay),
      note: 'nearest earlier day',
    );

    _expectAtTop(tester, _dayAgo(_emptyDay + 1));
    expect(noted, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('jumps back to a newer day after an older one', (tester) async {
    final container = await _pumpTimeline(tester);
    await _jump(tester, container, _dayAgo(50));
    _expectAtTop(tester, _dayAgo(50));

    await _jump(tester, container, _dayAgo(3));

    _expectAtTop(tester, _dayAgo(3));
    expect(tester.takeException(), isNull);
  });
}
