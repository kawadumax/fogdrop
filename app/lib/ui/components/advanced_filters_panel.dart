import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fogdrop/providers/search_provider.dart';

class AdvancedFiltersPanel extends ConsumerWidget {
  const AdvancedFiltersPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final year = ref.watch(searchYearProvider);
    final month = ref.watch(searchMonthProvider);
    final dow = ref.watch(searchDayOfWeekProvider);
    final colorScheme = Theme.of(context).colorScheme;

    final currentYear = DateTime.now().year;
    final years = List.generate(5, (i) => currentYear - i);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: colorScheme.surfaceContainerHighest.withAlpha(50),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '時間で絞り込み',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              DropdownMenu<int?>(
                initialSelection: year,
                label: const Text('年'),
                width: 100,
                onSelected: (val) =>
                    ref.read(searchYearProvider.notifier).update(val),
                dropdownMenuEntries: [
                  const DropdownMenuEntry(value: null, label: '指定なし'),
                  ...years.map(
                    (y) => DropdownMenuEntry(value: y, label: '$y年'),
                  ),
                ],
              ),
              DropdownMenu<int?>(
                initialSelection: month,
                label: const Text('月'),
                width: 100,
                onSelected: (val) =>
                    ref.read(searchMonthProvider.notifier).update(val),
                dropdownMenuEntries: [
                  const DropdownMenuEntry(value: null, label: '指定なし'),
                  ...List.generate(
                    12,
                    (i) => DropdownMenuEntry(value: i + 1, label: '${i + 1}月'),
                  ),
                ],
              ),
              DropdownMenu<int?>(
                initialSelection: dow,
                label: const Text('曜日'),
                width: 120,
                onSelected: (val) =>
                    ref.read(searchDayOfWeekProvider.notifier).update(val),
                dropdownMenuEntries: const [
                  DropdownMenuEntry(value: null, label: '指定なし'),
                  DropdownMenuEntry(value: 0, label: '日曜日'),
                  DropdownMenuEntry(value: 1, label: '月曜日'),
                  DropdownMenuEntry(value: 2, label: '火曜日'),
                  DropdownMenuEntry(value: 3, label: '水曜日'),
                  DropdownMenuEntry(value: 4, label: '木曜日'),
                  DropdownMenuEntry(value: 5, label: '金曜日'),
                  DropdownMenuEntry(value: 6, label: '土曜日'),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}
