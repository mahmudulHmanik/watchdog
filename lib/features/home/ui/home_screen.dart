import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/layout/adaptive.dart';
import 'package:watchdog/core/ui/actions_menu.dart';
import 'package:watchdog/data/models.dart';
import 'package:watchdog/data/repository.dart';
import 'package:watchdog/features/browse/browse_providers.dart';
import 'package:watchdog/features/browse/ui/title_grid.dart';
import 'package:watchdog/features/index/index_providers.dart';
import 'package:watchdog/features/index/ui/index_banner.dart';
import 'package:watchdog/features/index/ui/index_notices.dart';
import 'package:watchdog/features/index/ui/refresh_library.dart';
import 'package:watchdog/features/search/search_query.dart';
import 'package:watchdog/features/shell/shell_nav.dart';

import '../home_filter.dart';
import 'bdix_pill.dart';
import 'chip_bar.dart';
import 'continue_row.dart';

/// Home: chips, the Continue watching rail and an endless poster grid. Compact
/// windows get their own header and the index banner; wider ones have both in
/// the shell's top bar.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  BrowseSort _sort = BrowseSort.recentlyAdded;

  @override
  Widget build(BuildContext context) {
    final counts = ref.watch(countsProvider);
    final indexed = ref.watch(
      indexStateProvider.select((s) => s.value?.hasUsableData ?? false),
    );
    // Stored titles (or a committed first batch) -> normal Home; else the
    // friendly setup state. Never blocks the other tabs. Only the first read of
    // the counts waits: a reload keeps the grid (and its scroll position).
    final usable = indexed || (counts.value?.titles ?? 0) > 0;
    return Scaffold(
      // No text field: the keyboard (of a sheet) never moves the grid.
      resizeToAvoidBottomInset: false,
      body: SafeArea(
        child: counts.hasValue && usable
            ? _Browse(sort: _sort, onSort: (s) => setState(() => _sort = s))
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (chromeOf(context) == Chrome.compact) const _Header(),
                  Expanded(
                    child: counts.hasValue
                        ? const LibrarySetupView()
                        : counts.hasError
                        ? Center(child: Text('Error: ${counts.error}'))
                        : const Center(child: CircularProgressIndicator()),
                  ),
                ],
              ),
      ),
    );
  }
}

class _Browse extends ConsumerWidget {
  const _Browse({required this.sort, required this.onSort});
  final BrowseSort sort;
  final ValueChanged<BrowseSort> onSort;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final category = ref.watch(selectedCategoryProvider);
    final kind = ref.watch(homeKindProvider);
    final categoryName = ref.watch(
      categoriesProvider.select(
        (v) => v.value?.where((c) => c.id == category).firstOrNull?.name,
      ),
    );
    final indexing = ref.watch(
      indexStateProvider.select((s) => s.value?.running ?? false),
    );
    final revision = ref.watch(revisionProvider);
    final repo = ref.watch(repositoryProvider);
    final compact = chromeOf(context) == Chrome.compact;
    final pointer = isPointer(context);
    final all = category == null && kind == null;
    final filter = BrowseFilter(categoryId: category, kind: kind, sort: sort);
    final heading = switch (kind) {
      TitleKind.movie => 'Movies',
      TitleKind.series => 'Series',
      TitleKind.event => 'Events',
      null when category != null => categoryName ?? 'Category',
      null =>
        sort == BrowseSort.recentlyAdded ? 'Recently added' : 'All titles',
    };
    final empty = indexing
        ? 'Titles appear here as they are indexed.'
        : '${all ? 'No titles.' : 'No titles here.'} '
              '${pointer ? 'Press F5 to index.' : 'Pull down to index.'}';
    // The same slivers at every size, so a resize keeps the grid and its place.
    final grid = PagedTitleGrid(
      loader: (offset, limit) =>
          repo.browse(filter, offset: offset, limit: limit),
      resetToken: filter,
      refreshToken: revision,
      emptyText: empty,
      headers: [
        SliverToBoxAdapter(
          key: const ValueKey('home-top'),
          child: compact
              ? const Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [_Header(), IndexBanner()],
                )
              : const SizedBox.shrink(),
        ),
        const PinnedHeaderSliver(key: ValueKey('home-chips'), child: ChipBar()),
        const SliverToBoxAdapter(
          key: ValueKey('home-notice'),
          child: IndexNotice(),
        ),
        SliverToBoxAdapter(
          key: const ValueKey('home-continue'),
          child: all ? const ContinueRow() : const SizedBox.shrink(),
        ),
        SliverToBoxAdapter(
          key: const ValueKey('home-heading'),
          child: SectionHeader(
            heading,
            trailing: _SortButton(sort: sort, onSort: onSort),
          ),
        ),
      ],
    );
    // With a mouse there is the refresh button and F5 instead.
    if (pointer) return grid;
    return RefreshIndicator(
      onRefresh: () => refreshLibrary(context, ref),
      child: grid,
    );
  }
}

/// The compact header: name, BDIX pill, search and, with a mouse, refresh.
class _Header extends ConsumerWidget {
  const _Header();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pointer = isPointer(context);
    final indexing = ref.watch(
      indexStateProvider.select((s) => s.value?.running ?? false),
    );
    // A single line: very large text is held back, as in the shell's bars.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: LayoutBuilder(
        builder: (context, c) => Padding(
          padding: EdgeInsets.fromLTRB(gridEdge(c.maxWidth), 4, 4, 0),
          child: Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Semantics(
                      header: true,
                      child: const Text(
                        'watchdog',
                        softWrap: false,
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: c.maxWidth * 0.4),
                child: const FittedBox(
                  fit: BoxFit.scaleDown,
                  child: BdixPill(),
                ),
              ),
              if (pointer)
                IconButton(
                  key: const Key('home-refresh'),
                  tooltip: 'Refresh library (F5)',
                  onPressed: indexing
                      ? null
                      : () => unawaited(refreshLibrary(context, ref)),
                  icon: const Icon(Icons.refresh),
                ),
              IconButton(
                key: const Key('home-search'),
                tooltip: 'Search',
                onPressed: () => _openSearch(context, ref),
                icon: const Icon(Icons.search),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openSearch(BuildContext context, WidgetRef ref) {
    ref.read(shellNavProvider).goTab(tabSearch);
    final focus = ref.read(searchFocusProvider.notifier);
    // After the next frame: a tab still hidden cannot take the focus.
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (context.mounted) focus.request();
      })
      ..ensureVisualUpdate();
  }
}

const _sorts = <(BrowseSort, String, String, IconData)>[
  (BrowseSort.recentlyAdded, 'Added', 'Recently added', Icons.schedule),
  (BrowseSort.nameAsc, 'Name', 'Name (A-Z)', Icons.sort_by_alpha),
  (BrowseSort.yearDesc, 'Year', 'Year (newest first)', Icons.event),
];

/// "Added v" beside the grid's heading ("Sort [Added v]" on wide windows).
class _SortButton extends StatelessWidget {
  const _SortButton({required this.sort, required this.onSort});
  final BrowseSort sort;
  final ValueChanged<BrowseSort> onSort;

  @override
  Widget build(BuildContext context) {
    final wide = chromeOf(context) != Chrome.compact;
    final short = _sorts.firstWhere((s) => s.$1 == sort).$2;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (wide)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Text(
              'Sort',
              style: TextStyle(
                fontSize: 13,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        // This context: the popup hangs from the button.
        Builder(
          builder: (context) {
            void open() => unawaited(
              showActions(context, [
                for (final (value, _, label, icon) in _sorts)
                  MenuAction(
                    label,
                    value == sort ? Icons.check : icon,
                    () => onSort(value),
                    detail: value == sort ? 'Current order' : null,
                  ),
              ]),
            );
            final label = Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(short),
                const Icon(Icons.arrow_drop_down, size: 20),
              ],
            );
            return Tooltip(
              message: 'Sort order',
              child: wide
                  ? OutlinedButton(
                      key: const Key('home-sort'),
                      onPressed: open,
                      child: label,
                    )
                  : TextButton(
                      key: const Key('home-sort'),
                      onPressed: open,
                      child: label,
                    ),
            );
          },
        ),
      ],
    );
  }
}
