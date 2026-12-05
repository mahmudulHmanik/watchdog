/// Side navigation: the rail, the full guide and the drawer.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/layout/adaptive.dart';
import 'package:watchdog/core/theme/app_theme.dart';
import 'package:watchdog/core/ui/hover_frame.dart';
import 'package:watchdog/data/models.dart';
import 'package:watchdog/features/browse/browse_providers.dart';
import 'package:watchdog/features/downloads/downloads_providers.dart';
import 'package:watchdog/features/index/ui/index_format.dart';

import 'top_bar.dart';

/// The four tabs, in `navIndexProvider` order.
const shellDestinations = <({IconData icon, String label})>[
  (icon: Icons.home_outlined, label: 'Home'),
  (icon: Icons.search, label: 'Search'),
  (icon: Icons.download_outlined, label: 'Downloads'),
  (icon: Icons.settings_outlined, label: 'Settings'),
];

/// Number of unfinished downloads, in the accent colour.
class CountBadge extends StatelessWidget {
  const CountBadge(this.count, {super.key});
  final int count;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Semantics(
      label: '$count unfinished',
      excludeSemantics: true,
      child: Container(
        key: const Key('download-count'),
        constraints: const BoxConstraints(minWidth: 16),
        padding: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(color: t.accent, borderRadius: t.radius(999)),
        child: Text(
          count > 99 ? '99+' : '$count',
          textAlign: TextAlign.center,
          textScaler: TextScaler.noScaling,
          style: TextStyle(
            fontSize: 10,
            height: 1.5,
            fontWeight: FontWeight.w700,
            color: t.palette.onAccent,
          ),
        ),
      ),
    );
  }
}

/// A destination's icon; Downloads carries the [CountBadge] on its corner.
class TabIcon extends ConsumerWidget {
  const TabIcon(this.tab, {super.key});
  final int tab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final icon = Icon(shellDestinations[tab].icon);
    final n = tab == tabDownloads ? ref.watch(activeDownloadCountProvider) : 0;
    if (n == 0) return icon;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        icon,
        Positioned(left: 14, top: -6, child: CountBadge(n)),
      ],
    );
  }
}

/// The narrow side navigation (medium windows, or the collapsed guide).
class SideRail extends ConsumerWidget {
  const SideRail({super.key, required this.onTab});
  final ValueChanged<int> onTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) => DecoratedBox(
    position: DecorationPosition.foreground,
    decoration: BoxDecoration(
      border: Border(right: BorderSide(color: context.tokens.border)),
    ),
    child: MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: NavigationRail(
        scrollable: true,
        selectedIndex: ref.watch(navIndexProvider),
        onDestinationSelected: onTab,
        destinations: [
          for (final (i, d) in shellDestinations.indexed)
            NavigationRailDestination(
              // Any padding widens the rail past its 72.
              padding: EdgeInsets.zero,
              icon: TabIcon(i),
              label: SizedBox(
                width: Dim.rail - 4,
                child: FittedBox(fit: BoxFit.scaleDown, child: Text(d.label)),
              ),
            ),
        ],
      ),
    ),
  );
}

/// The full guide beside the content.
class SideGuide extends StatelessWidget {
  const SideGuide({super.key, required this.onTab, required this.onCategory});
  final ValueChanged<int> onTab;
  final ValueChanged<Category> onCategory;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Material(
      color: t.palette.bar,
      shape: Border(right: BorderSide(color: t.border)),
      child: SafeArea(
        top: false,
        right: false,
        child: SizedBox(
          width: Dim.guide,
          child: GuideList(onTab: onTab, onCategory: onCategory),
        ),
      ),
    );
  }
}

/// The guide behind the menu button where there is no room (or no wish) for it
/// beside the content.
class ShellDrawer extends StatelessWidget {
  const ShellDrawer({
    super.key,
    required this.headerHeight,
    required this.onClose,
    required this.onTab,
    required this.onCategory,
  });
  final double headerHeight;
  final VoidCallback onClose;
  final ValueChanged<int> onTab;
  final ValueChanged<Category> onCategory;

  @override
  Widget build(BuildContext context) => Drawer(
    child: SafeArea(
      right: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.3,
            child: SizedBox(
              height: headerHeight,
              child: Row(
                children: [
                  SizedBox(
                    width: Dim.rail,
                    child: Center(
                      child: IconButton(
                        key: const Key('drawer-close'),
                        tooltip: 'Close guide',
                        onPressed: onClose,
                        icon: const Icon(Icons.menu),
                      ),
                    ),
                  ),
                  Flexible(child: Wordmark(onTap: () => onTab(tabHome))),
                ],
              ),
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: GuideList(onTab: onTab, onCategory: onCategory),
          ),
        ],
      ),
    ),
  );
}

/// The destinations, then the categories with their title counts. A category
/// is marked while it is Home's selected chip.
class GuideList extends ConsumerWidget {
  const GuideList({super.key, required this.onTab, required this.onCategory});
  final ValueChanged<int> onTab;
  final ValueChanged<Category> onCategory;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tab = ref.watch(navIndexProvider);
    final selected = ref.watch(selectedCategoryProvider);
    final downloading = ref.watch(activeDownloadCountProvider);
    final categories = [...?ref.watch(categoriesProvider).value]
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return CustomScrollView(
      primary: false,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
          sliver: SliverList.builder(
            itemCount: shellDestinations.length,
            itemBuilder: (_, i) {
              final d = shellDestinations[i];
              return _GuideRow(
                key: Key('guide-tab-$i'),
                icon: d.icon,
                label: d.label,
                selected: tab == i,
                trailing: i == tabDownloads && downloading > 0
                    ? CountBadge(downloading)
                    : null,
                onTap: () => onTab(i),
              );
            },
          ),
        ),
        if (categories.isNotEmpty) ...[
          const SliverToBoxAdapter(child: Divider(height: 1)),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 16, 4),
              child: Semantics(
                header: true,
                child: Text(
                  'Categories',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: muted,
                  ),
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            sliver: SliverList.builder(
              itemCount: categories.length,
              itemBuilder: (_, i) {
                final c = categories[i];
                return _GuideRow(
                  key: Key('guide-category-${c.id}'),
                  label: c.name,
                  tooltip: c.name,
                  selected: tab == tabHome && selected == c.id,
                  trailing: Text(
                    fmtCount(c.titleCount),
                    style: TextStyle(fontSize: 12, color: muted),
                  ),
                  onTap: () => onCategory(c),
                );
              },
            ),
          ),
        ],
      ],
    );
  }
}

class _GuideRow extends StatelessWidget {
  const _GuideRow({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.trailing,
    this.tooltip,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final Widget? trailing;

  /// Names are cut off here, most of all in the monospace shape.
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final cs = Theme.of(context).colorScheme;
    // One node for screen readers: name, count, selected.
    final row = MergeSemantics(
      child: HoverFrame(
        onTap: onTap,
        builder: (context, hovered, focused) => Semantics(
          selected: selected,
          child: Container(
            constraints: const BoxConstraints(minHeight: 40),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: selected
                ? t.selected(r: 10)
                : BoxDecoration(
                    color: hovered ? t.hi : null,
                    borderRadius: t.radius(10),
                    // As wide as the selected border, so rows never shift.
                    border: Border.all(
                      color: focused ? t.accent : Colors.transparent,
                      width: t.box ? 2 : 1,
                    ),
                  ),
            child: Row(
              children: [
                if (icon != null) ...[
                  Icon(
                    icon,
                    size: 22,
                    color: selected ? t.accent : cs.onSurfaceVariant,
                  ),
                  const SizedBox(width: 16),
                ],
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                      color: selected ? t.accent : null,
                    ),
                  ),
                ),
                if (trailing != null) ...[const SizedBox(width: 8), trailing!],
              ],
            ),
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: tooltip == null
          ? row
          : Tooltip(
              message: tooltip,
              waitDuration: const Duration(milliseconds: 600),
              excludeFromSemantics: true,
              child: row,
            ),
    );
  }
}
