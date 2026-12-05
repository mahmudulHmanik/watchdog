import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/layout/adaptive.dart';
import 'package:watchdog/core/ui/actions_menu.dart';
import 'package:watchdog/data/models.dart';
import 'package:watchdog/features/browse/title_actions.dart';

import 'title_card.dart';
import 'title_tile.dart';

/// Horizontal inset of a poster grid [width] wide. Headings and rows above the
/// grid use it so that they line up.
double gridEdge(double width) =>
    PosterGridSpec.of(width, TextScaler.noScaling).padding;

/// An endless, lazy poster grid under optional header slivers: [pageSize] titles
/// are read at a time, as the end comes into view.
///
/// A new [refreshToken] reads the same list again in place: the scroll position
/// stays, the pages in view are replaced at once and the others when they come
/// into view. A new [resetToken] (or key) starts over from the top: use it when
/// the list itself changes (filter, sort, query).
class PagedTitleGrid extends StatefulWidget {
  const PagedTitleGrid({
    super.key,
    required this.loader,
    this.refreshToken,
    this.resetToken,
    this.headers = const [],
    this.query = '',
    this.rowsOnCompact = false,
    this.onLoaded,
    this.emptyText = 'Nothing here.',
    this.pageSize = 60,
  });

  /// Up to `limit` titles from `offset` on; fewer means the list ends there.
  final Future<List<MediaTitle>> Function(int offset, int limit) loader;
  final Object? refreshToken;
  final Object? resetToken;

  /// Slivers above the titles.
  final List<Widget> headers;

  /// Picked out in the names.
  final String query;

  /// Compact windows show [TitleTile] rows instead of cards.
  final bool rowsOnCompact;

  /// Called after each page with (titles loaded, no more to come).
  final void Function(int count, bool done)? onLoaded;
  final String emptyText;
  final int pageSize;

  @override
  State<PagedTitleGrid> createState() => _PagedTitleGridState();
}

class _PagedTitleGridState extends State<PagedTitleGrid> {
  final _scroll = ScrollController();
  final _items = <MediaTitle>[];

  /// For each loaded page, the number of refreshes it is up to date with.
  final _readAt = <int>[];

  /// Pages being read.
  final _reading = <int>{};
  int _refreshes = 0, _resets = 0;
  bool _done = false;
  Object? _error;

  /// Title id -> its first row; dropped when the rows change.
  Map<int, int>? _rows;

  @override
  void initState() {
    super.initState();
    unawaited(_load(0));
  }

  @override
  void didUpdateWidget(PagedTitleGrid old) {
    super.didUpdateWidget(old);
    if (old.resetToken != widget.resetToken ||
        old.pageSize != widget.pageSize) {
      _reset();
    } else if (old.refreshToken != widget.refreshToken) {
      _refresh();
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _reset() {
    _resets++;
    _items.clear();
    _readAt.clear();
    _reading.clear();
    _rows = null;
    _done = false;
    _error = null;
    unawaited(_load(0));
    // After this frame: scrolling notifies listeners, which may not rebuild now.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients && _scroll.offset > 0) {
        _scroll.jumpTo(0);
      }
    });
  }

  void _refresh() {
    _refreshes++;
    if (_error != null) {
      _error = null;
      _done = false;
    }
    // Rows in view ask for their page as they rebuild; an empty list has none.
    if (_items.isEmpty) unawaited(_load(0));
  }

  Future<void> _load(int page) async {
    if (!_reading.add(page)) return;
    final resets = _resets, refreshes = _refreshes;
    List<MediaTitle>? read;
    Object? error;
    try {
      read = await widget.loader(page * widget.pageSize, widget.pageSize);
    } catch (e) {
      error = e;
    }
    if (!mounted || resets != _resets) return;
    _reading.remove(page);
    if (read != null) {
      final titles = read;
      setState(() => _apply(page, titles, refreshes));
      widget.onLoaded?.call(_items.length, _done);
    } else if (page < _readAt.length) {
      // A failed re-read keeps the old rows until the next refresh.
      _readAt[page] = refreshes;
    } else {
      setState(() {
        _error = error;
        _done = true;
      });
    }
    // A refresh that arrived while an empty list was being read.
    if (mounted && _items.isEmpty && refreshes != _refreshes) {
      unawaited(_load(0));
    }
  }

  void _apply(int page, List<MediaTitle> titles, int refreshes) {
    final size = widget.pageSize, start = page * size;
    if (start > _items.length) return; // the list shrank meanwhile
    final last = start + size >= _items.length;
    _items.replaceRange(start, math.min(start + size, _items.length), titles);
    if (titles.length < size) {
      _items.removeRange(start + titles.length, _items.length);
      _done = true;
    } else if (last) {
      _done = false;
    }
    final pages = (_items.length + size - 1) ~/ size;
    if (_readAt.length > pages) _readAt.length = pages;
    while (_readAt.length < pages) {
      _readAt.add(refreshes);
    }
    if (page < pages) _readAt[page] = refreshes;
    _error = null;
    _rows = null;
  }

  /// Reads [page] after this frame (rows ask while they are being built).
  void _want(int page) {
    if (_reading.contains(page)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_load(page));
    });
  }

  Map<int, int> get _firstRows {
    var rows = _rows;
    if (rows == null) {
      rows = _rows = <int, int>{};
      for (var i = 0; i < _items.length; i++) {
        rows.putIfAbsent(_items[i].id, () => i);
      }
    }
    return rows;
  }

  /// Rows keep their element (and focus) when a refresh moves them. A title
  /// seen twice (between two page reads) gets a key of its own.
  Key _keyOf(int i) {
    final id = _items[i].id;
    return ValueKey<(int, int)>((id, _firstRows[id] == i ? 0 : i + 1));
  }

  int? _rowOf(Key key) {
    if (key is! ValueKey<(int, int)>) return null;
    final (id, copy) = key.value;
    final i = copy == 0 ? _firstRows[id] : copy - 1;
    return i == null || i >= _items.length || _items[i].id != id ? null : i;
  }

  Widget _item(int i, Widget Function(MediaTitle t) build) {
    if (i >= _items.length) {
      _want(_items.length ~/ widget.pageSize);
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: CircularProgressIndicator(),
        ),
      );
    }
    final page = i ~/ widget.pageSize;
    if (_readAt[page] != _refreshes) _want(page);
    return KeyedSubtree(key: _keyOf(i), child: build(_items[i]));
  }

  Widget _titles(BuildContext context, double width) {
    if (_items.isEmpty) {
      if (!_done) {
        return const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          ),
        );
      }
      return SliverFillRemaining(
        hasScrollBody: false,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              _error != null ? 'Error: $_error' : widget.emptyText,
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }
    final count = _items.length + (_done ? 0 : 1);
    final bottom = 24 + MediaQuery.paddingOf(context).bottom;
    if (widget.rowsOnCompact && chromeOf(context) == Chrome.compact) {
      return SliverPadding(
        padding: EdgeInsets.only(bottom: bottom),
        sliver: SliverList.builder(
          itemCount: count,
          findChildIndexCallback: _rowOf,
          itemBuilder: (_, i) => _item(i, (t) => _Row(t, widget.query)),
        ),
      );
    }
    final spec = PosterGridSpec.of(width, MediaQuery.textScalerOf(context));
    return SliverPadding(
      padding: EdgeInsets.fromLTRB(spec.padding, 4, spec.padding, bottom),
      sliver: SliverGrid.builder(
        gridDelegate: spec.delegate,
        itemCount: count,
        findChildIndexCallback: _rowOf,
        itemBuilder: (_, i) =>
            _item(i, (t) => TitleCard(t, query: widget.query)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => CustomScrollView(
      controller: _scroll,
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [...widget.headers, _titles(context, constraints.maxWidth)],
    ),
  );
}

/// A result row on compact windows, with the same menu as a card.
class _Row extends ConsumerWidget {
  const _Row(this.title, this.query);
  final MediaTitle title;
  final String query;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    List<MenuAction> actions() => titleMenu(context, ref, title);
    return PlayRegion(
      onPlay: () => unawaited(playTitle(context, title)),
      actions: actions,
      child: TitleTile(title, query: query, trailing: OverflowButton(actions)),
    );
  }
}
