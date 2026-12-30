import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show SystemNavigator;
import '../../theme/design_tokens.dart';
import '../../services/incoming_share.dart';
import '../../deployment/share_location.dart';
import '../../editor/fog_article.dart';
import '../components/daily_note_actions.dart';
import '../components/timeline_calendar_button.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fogdrop/providers/drops_provider.dart';
import 'package:fogdrop/providers/timeline_jump_provider.dart';
import 'package:fogdrop/ui/layouts/responsive_layout.dart';
import 'package:fogdrop/ui/components/fog_timeline.dart';
import 'package:fogdrop/ui/components/fog_card_from_timeline.dart'
    show fogTimelineLaneWidth, fogTimelineSideInset;
import 'package:fogdrop/ui/components/inline_composer.dart';
import 'package:fogdrop/ui/components/mobile_composer_sheet.dart';
import 'package:fogdrop/ui/components/sidebar_drop_list.dart';
import 'package:fogdrop/ui/components/drop_glyph.dart';
import 'package:fogdrop/ui/components/water_motion.dart';
import 'package:fogdrop/ui/pages/all_drops_page.dart';
import 'package:fogdrop/ui/pages/settings_page.dart';
import '../pages/managed_todos_page.dart';
import 'package:fogdrop/l10n/app_localizations.dart';

String _taskTitle(BuildContext context) =>
    Localizations.localeOf(context).languageCode == 'ja' ? 'タスク' : 'Tasks';

void _openManagedTodos(BuildContext context) => Navigator.of(
  context,
).push(MaterialPageRoute(builder: (_) => const ManagedTodosPage()));

class HomeLayout extends StatefulWidget {
  const HomeLayout({super.key});

  @override
  State<HomeLayout> createState() => _HomeLayoutState();
}

class _HomeLayoutState extends State<HomeLayout> {
  StreamSubscription<void>? _shares;
  bool _showingShare = false;

  @override
  void initState() {
    super.initState();
    _shares = IncomingShares.instance.available.listen(
      (_) => _openAndroidShare(),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (kIsWeb && Uri.base.queryParameters['open_settings'] == 'mastodon') {
        Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => const SettingsPage()));
        return;
      }
      final share = takeShareLocation();
      final article = share == null ? null : FogArticle.fromShare(share);
      if (article == null) {
        _openAndroidShare();
        return;
      }
      _openSharedComposer(MobileComposerSheet(sharedArticle: article));
    });
  }

  @override
  void dispose() {
    _shares?.cancel();
    super.dispose();
  }

  /// Opens the composer with text shared from another Android app. Nothing
  /// is posted until the person presses Post; after that, a share that opened
  /// the app goes back to the app it came from.
  Future<void> _openAndroidShare() async {
    if (_showingShare) return;
    final share = await IncomingShares.instance.take();
    final draft = share == null ? null : sharedDraft(share);
    if (draft == null || !mounted) return;
    final posted = await _openSharedComposer(
      MobileComposerSheet(sharedText: draft.body, sharedArticle: draft.article),
    );
    if (posted == true && share!.launch) await SystemNavigator.pop();
  }

  Future<bool?> _openSharedComposer(MobileComposerSheet sheet) async {
    _showingShare = true;
    try {
      return await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        isDismissible: false,
        enableDrag: false,
        builder: (_) => sheet,
      );
    } finally {
      _showingShare = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ResponsiveLayout(
        mobileBody: const _MobileLayout(),
        tabletBody: const _TabletLayout(),
        desktopBody: const _DesktopLayout(),
      ),
    );
  }
}

class _MobileLayout extends ConsumerWidget {
  const _MobileLayout();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);

    final l10n = AppLocalizations.of(context)!;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          l10n.timeline,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        actions: [
          IconButton(
            tooltip: _taskTitle(context),
            icon: const Icon(Icons.fact_check_outlined),
            onPressed: () => _openManagedTodos(context),
          ),
          const TimelineRefreshButton(key: ValueKey('timeline-refresh')),
          TimelineCalendarButton(
            key: const ValueKey('timeline-calendar'),
            onJump: (date) =>
                ref.read(timelineJumpProvider.notifier).jumpToDate(date),
          ),
          _TimelineSearchButton(onPressed: () => _openDropSearch(context)),
        ],
      ),
      body: const FogTimeline(),
      bottomNavigationBar: DecoratedBox(
        key: const ValueKey('mobile-nav-boundary'),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainer,
          border: Border(
            top: BorderSide(color: theme.colorScheme.outlineVariant),
          ),
        ),
        // Reserve room for the rule; the nav's own surface would paint over it.
        child: Padding(
          padding: const EdgeInsets.only(top: 1),
          child: BottomNavigationBar(
            selectedItemColor: theme.colorScheme.primary,
            onTap: (index) {
              if (index == 1) {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const AllDropsPage()),
                );
              } else if (index == 2) {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const SettingsPage()),
                );
              }
            },
            items: [
              BottomNavigationBarItem(
                icon: const Icon(Icons.timeline),
                label: l10n.timeline,
              ),
              BottomNavigationBarItem(
                icon: const DropGlyph(filled: false),
                activeIcon: const DropGlyph(),
                label: l10n.dropsTab,
              ),
              BottomNavigationBarItem(
                icon: const Icon(Icons.settings),
                label: l10n.settingsTab,
              ),
            ],
            elevation: 0,
            backgroundColor: theme.colorScheme.surfaceContainer,
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey('open-fog-composer'),
        tooltip: l10n.writeFog,
        onPressed: () {
          showModalBottomSheet(
            context: context,
            isScrollControlled: true,
            isDismissible: false,
            enableDrag: false,
            backgroundColor: Colors.transparent,
            builder: (context) => const MobileComposerSheet(),
          );
        },
        icon: const Icon(Icons.add),
        label: Text(l10n.fogComposerTitle),
      ),
    );
  }
}

class _TabletLayout extends ConsumerWidget {
  const _TabletLayout();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final dropsAsync = ref.watch(dropsProvider);

    return Row(
      children: [
        NavigationRail(
          selectedIndex: 0,
          onDestinationSelected: (int index) {
            if (index == 1) {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const AllDropsPage(autofocusSearch: true),
                ),
              );
            } else if (index == 2) {
              _openManagedTodos(context);
            } else if (index == 3) {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const SettingsPage()),
              );
            }
          },
          labelType: NavigationRailLabelType.all,
          selectedIconTheme: IconThemeData(color: theme.colorScheme.primary),
          selectedLabelTextStyle: TextStyle(color: theme.colorScheme.primary),
          destinations: [
            NavigationRailDestination(
              icon: const Icon(Icons.timeline),
              label: Text(l10n.timeline),
            ),
            NavigationRailDestination(
              icon: const Icon(Icons.add_box),
              label: Text(l10n.newDrop),
            ),
            NavigationRailDestination(
              icon: const Icon(Icons.fact_check_outlined),
              label: const Text('Tasks'),
            ),
            NavigationRailDestination(
              icon: const Icon(Icons.settings),
              label: Text(l10n.settingsTab),
            ),
          ],
        ),
        const VerticalDivider(thickness: 1, width: 1),
        SizedBox(
          width: 200,
          child: dropsAsync.when(
            loading: () => const Center(child: WaterLoader()),
            error: (err, stack) => Center(child: Text('Error: $err')),
            data: (drops) {
              final bookmarkedDrops = drops
                  .where((d) => d.isBookmarked)
                  .toList();
              final latestDrops = drops.take(5).toList();

              return ListView(
                children: [
                  const SizedBox(height: 16),
                  SidebarDropList(
                    title: l10n.bookmarkedDrops,
                    icon: Icons.bookmark,
                    drops: bookmarkedDrops,
                  ),
                  if (bookmarkedDrops.isNotEmpty && latestDrops.isNotEmpty)
                    const Divider(height: 16),
                  SidebarDropList(
                    title: l10n.latestDrops,
                    icon: Icons.history,
                    drops: latestDrops,
                  ),
                ],
              );
            },
          ),
        ),
        const VerticalDivider(thickness: 1, width: 1),
        Expanded(
          child: Column(
            children: [
              _WideTimelineToolbar(onSearch: () => _openDropSearch(context)),
              const Expanded(child: FogTimeline()),
              const InlineComposer(),
            ],
          ),
        ),
      ],
    );
  }
}

void _openDropSearch(BuildContext context) => Navigator.of(
  context,
).push(MaterialPageRoute(builder: (_) => const AllDropsPage()));

class _TimelineSearchButton extends StatelessWidget {
  const _TimelineSearchButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    key: const ValueKey('timeline-search'),
    tooltip: MaterialLocalizations.of(context).searchFieldLabel,
    icon: const Icon(Icons.search),
    onPressed: onPressed,
  );
}

class _WideTimelineToolbar extends ConsumerWidget {
  const _WideTimelineToolbar({required this.onSearch});

  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: fogTimelineSideInset),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: fogTimelineLaneWidth),
        child: Row(
          children: [
            Expanded(
              child: Text(
                AppLocalizations.of(context)!.timeline,
                style: Theme.of(context).textTheme.titleMedium,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const TimelineRefreshButton(key: ValueKey('timeline-refresh')),
            TimelineCalendarButton(
              key: const ValueKey('timeline-calendar'),
              onJump: (date) =>
                  ref.read(timelineJumpProvider.notifier).jumpToDate(date),
            ),
            _TimelineSearchButton(onPressed: onSearch),
          ],
        ),
      ),
    ),
  );
}

enum _DesktopSection { timeline, drops, settings }

class _DesktopLayout extends ConsumerStatefulWidget {
  const _DesktopLayout();

  @override
  ConsumerState<_DesktopLayout> createState() => _DesktopLayoutState();
}

class _DesktopLayoutState extends ConsumerState<_DesktopLayout> {
  _DesktopSection _section = _DesktopSection.timeline;
  final Set<_DesktopSection> _visited = {_DesktopSection.timeline};

  void _show(_DesktopSection section) {
    if (section == _section) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _section = section;
      _visited.add(section);
    });
  }

  Widget _sectionView(_DesktopSection section) {
    if (!_visited.contains(section)) return const SizedBox.shrink();
    final body = switch (section) {
      _DesktopSection.timeline => Column(
        children: [
          _WideTimelineToolbar(onSearch: () => _show(_DesktopSection.drops)),
          const Expanded(child: FogTimeline()),
          const InlineComposer(),
        ],
      ),
      _DesktopSection.drops => const _DesktopPageLane(
        key: ValueKey('desktop-drops-lane'),
        maxWidth: 880,
        child: AllDropsPage(),
      ),
      _DesktopSection.settings => const _DesktopPageLane(
        key: ValueKey('desktop-settings-lane'),
        maxWidth: 760,
        child: SettingsPage(),
      ),
    };
    // Preserve drafts, search and scroll positions when crossing sections.
    return HeroMode(
      enabled: section == _section,
      child: TickerMode(enabled: section == _section, child: body),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dropsAsync = ref.watch(dropsProvider);
    final l10n = AppLocalizations.of(context)!;

    return Row(
      children: [
        Container(
          key: const ValueKey('desktop-sidebar'),
          width: 250,
          color: theme.colorScheme.surfaceContainerLow,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 24),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16.0),
                child: ElevatedButton.icon(
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) =>
                            const AllDropsPage(autofocusSearch: true),
                      ),
                    );
                  },
                  icon: Icon(Icons.add, color: theme.colorScheme.onPrimary),
                  label: Text(
                    l10n.newDrop,
                    style: TextStyle(color: theme.colorScheme.onPrimary),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: theme.colorScheme.primary,
                    // The height holds on desktop too (no compact density),
                    // so "Today's note" under it stays a step shorter.
                    visualDensity: VisualDensity.standard,
                    minimumSize: const Size.fromHeight(
                      AppSidebar.primaryActionHeight,
                    ),
                    shape: const RoundedRectangleBorder(
                      borderRadius: AppRadius.sidebarActionAll,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              // Same side inset as "New Drop" so both buttons line up.
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: AppSpace.lg),
                child: DailyNoteActions(label: true, showDate: false),
              ),
              _SidebarItem(
                icon: const Icon(Icons.timeline),
                label: l10n.timeline,
                isSelected: _section == _DesktopSection.timeline,
                onTap: () => _show(_DesktopSection.timeline),
              ),
              _SidebarItem(
                icon: DropGlyph(filled: _section == _DesktopSection.drops),
                label: l10n.dropsTab,
                isSelected: _section == _DesktopSection.drops,
                onTap: () => _show(_DesktopSection.drops),
              ),
              _SidebarItem(
                icon: const Icon(Icons.fact_check_outlined),
                label: 'Tasks',
                isSelected: false,
                onTap: () => _openManagedTodos(context),
              ),
              _SidebarItem(
                icon: const Icon(Icons.settings),
                label: l10n.settingsTab,
                isSelected: _section == _DesktopSection.settings,
                onTap: () => _show(_DesktopSection.settings),
              ),
              const Divider(height: 32),
              Expanded(
                child: dropsAsync.when(
                  loading: () => const Center(child: WaterLoader()),
                  error: (err, stack) => Center(child: Text('Error: $err')),
                  data: (drops) {
                    final bookmarkedDrops = drops
                        .where((d) => d.isBookmarked)
                        .toList();
                    final latestDrops = drops.take(5).toList();

                    return ListView(
                      children: [
                        SidebarDropList(
                          title: l10n.bookmarkedDrops,
                          icon: Icons.bookmark,
                          drops: bookmarkedDrops,
                        ),
                        if (bookmarkedDrops.isNotEmpty &&
                            latestDrops.isNotEmpty)
                          const Divider(height: 16),
                        SidebarDropList(
                          title: l10n.latestDrops,
                          icon: Icons.history,
                          drops: latestDrops,
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        const VerticalDivider(thickness: 1, width: 1),
        Expanded(
          child: IndexedStack(
            index: _section.index,
            sizing: StackFit.expand,
            children: _DesktopSection.values.map(_sectionView).toList(),
          ),
        ),
      ],
    );
  }
}

class _DesktopPageLane extends StatelessWidget {
  const _DesktopPageLane({
    super.key,
    required this.maxWidth,
    required this.child,
  });

  final double maxWidth;
  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: SizedBox(
          width: double.infinity,
          height: double.infinity,
          child: child,
        ),
      ),
    ),
  );
}

class _SidebarItem extends StatelessWidget {
  final Widget icon;
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  const _SidebarItem({
    required this.icon,
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return ListTile(
      leading: IconTheme.merge(
        data: IconThemeData(
          color: isSelected ? theme.colorScheme.primary : theme.iconTheme.color,
        ),
        child: icon,
      ),
      title: Text(
        label,
        style: TextStyle(
          color: isSelected
              ? theme.colorScheme.primary
              : theme.textTheme.bodyLarge?.color,
          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
        ),
      ),
      selected: isSelected,
      onTap: onTap,
    );
  }
}
