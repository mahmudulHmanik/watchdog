import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/layout/adaptive.dart';
import 'package:watchdog/data/models.dart';
import 'package:watchdog/data/repository.dart';
import 'package:watchdog/features/browse/browse_providers.dart';
import 'package:watchdog/features/browse/ui/title_grid.dart';
import 'package:watchdog/features/index/index_providers.dart';
import 'package:watchdog/features/index/ui/index_banner.dart';
import 'package:watchdog/features/index/ui/index_notices.dart';

import '../search_providers.dart';
import '../search_query.dart';
import 'filter_bar.dart';
import 'people_strip.dart';
import 'search_field.dart';

/// Inset of the compact lines above the result rows.
const _rowEdge = 16.0;

/// Search. Compact windows get the box, one scrolling row of filters, the actor
/// strip and result rows; wider ones have the box in the shell's top bar,
/// filters and actors over as many lines as they need, and a poster grid.
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  /// How many results are loaded, and for which query and filter.
  (String, BrowseFilter)? _counted;
  int _count = 0;
  bool _done = true;

  @override
  Widget build(BuildContext context) {
    // Text set from outside the box reaches the results too.
    ref.listen(searchQueryProvider, (_, text) {
      if (text.trim() != ref.read(searchResultsQueryProvider)) {
        ref.read(searchResultsQueryProvider.notifier).typed(text);
      }
    });
    final compact = chromeOf(context) == Chrome.compact;
    final q = ref.watch(searchResultsQueryProvider);
    final filter = ref.watch(searchFilterProvider);
    final hasTmdb = ref.watch(tmdbHasDataProvider).value ?? false;
    final people = hasTmdb && q.isNotEmpty
        ? ref.watch(peopleMatchesProvider(q)).value ?? const <PersonHit>[]
        : const <PersonHit>[];
    final revision = ref.watch(revisionProvider);
    final repo = ref.watch(repositoryProvider);
    final indexing = ref.watch(
      indexStateProvider.select((s) => s.value?.running ?? false),
    );
    final list = (q, filter);
    return Scaffold(
      key: const Key('search-screen'),
      // The box is at the top and the keyboard covers the foot of the results:
      // the results are not laid out again on every frame of its animation.
      resizeToAvoidBottomInset: false,
      body: SafeArea(
        bottom: false,
        // The same children at every size, so a resize keeps the results.
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (compact) const _Header() else const SizedBox.shrink(),
            if (compact) const IndexBanner() else const SizedBox.shrink(),
            Expanded(
              child: PagedTitleGrid(
                query: q,
                rowsOnCompact: true,
                resetToken: list,
                refreshToken: revision,
                emptyText: indexing
                    ? 'No matches yet. Still indexing…'
                    : 'No matches.',
                onLoaded: (n, done) => setState(() {
                  _counted = list;
                  _count = n;
                  _done = done;
                }),
                loader: (offset, limit) => q.isEmpty
                    ? repo.browse(filter, offset: offset, limit: limit)
                    : repo.search(
                        q,
                        filter: filter,
                        offset: offset,
                        limit: limit,
                      ),
                headers: [
                  // On compact windows the filter row stays at hand.
                  PinnedHeaderSliver(
                    key: const ValueKey('search-row'),
                    child: compact
                        ? Material(
                            color: Theme.of(context).scaffoldBackgroundColor,
                            child: const FilterBar(),
                          )
                        : const SizedBox.shrink(),
                  ),
                  SliverToBoxAdapter(
                    key: const ValueKey('search-filters'),
                    child: compact
                        ? const SizedBox.shrink()
                        : const FilterBar(wrap: true),
                  ),
                  SliverToBoxAdapter(
                    key: const ValueKey('search-people'),
                    child: people.isEmpty
                        ? const SizedBox.shrink()
                        : PeopleStrip(
                            people: people,
                            wrap: !compact,
                            onPick: (p) => showPersonTitles(ref, p),
                          ),
                  ),
                  SliverToBoxAdapter(
                    key: const ValueKey('search-count'),
                    child: _Inset(
                      compact: compact,
                      child: _CountLine(
                        query: q,
                        count: _counted == list
                            ? '$_count${_done ? '' : '+'}'
                            : null,
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    key: const ValueKey('search-note'),
                    child: _Inset(
                      compact: compact,
                      // The note brings the compact inset with it.
                      less: _rowEdge,
                      child: const StillIndexingNote(),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The compact header: back to Home and the search box.
class _Header extends ConsumerWidget {
  const _Header();

  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 8, 16, 0),
    child: Row(
      children: [
        IconButton(
          tooltip: 'Back',
          constraints: const BoxConstraints.tightFor(width: 44, height: 44),
          icon: const Icon(Icons.arrow_back),
          onPressed: () => ref.read(navIndexProvider.notifier).go(tabHome),
        ),
        const Expanded(child: SearchField()),
      ],
    ),
  );
}

/// Lines [child] up with the results under it.
class _Inset extends StatelessWidget {
  const _Inset({required this.compact, required this.child, this.less = 0});
  final bool compact;
  final double less;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final edge = compact ? _rowEdge : gridEdge(c.maxWidth);
      return Padding(
        padding: EdgeInsets.symmetric(
          horizontal: edge > less ? edge - less : 0,
        ),
        child: child,
      );
    },
  );
}

/// "Showing results for dune · 12+ matches".
class _CountLine extends StatelessWidget {
  const _CountLine({required this.query, required this.count});
  final String query;

  /// Null while the first page is on its way.
  final String? count;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 4),
      child: Text.rich(
        TextSpan(
          style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
          children: [
            TextSpan(
              text: query.isEmpty ? 'Showing all' : 'Showing results for ',
            ),
            if (query.isNotEmpty)
              TextSpan(
                text: query,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: cs.onSurface,
                ),
              ),
            if (count != null) TextSpan(text: ' · $count matches'),
          ],
        ),
      ),
    );
  }
}
