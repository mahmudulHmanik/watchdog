import 'dart:async';

import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/layout/adaptive.dart';
import 'package:watchdog/core/theme/app_theme.dart';
import 'package:watchdog/data/models.dart';
import 'package:watchdog/features/browse/browse_providers.dart';
import 'package:watchdog/features/browse/ui/title_grid.dart';
import 'package:watchdog/features/home/home_filter.dart';

import 'category_picker.dart';

typedef _Chip = ({String id, String label, bool selected, VoidCallback pick});

/// Room left beside a chip scrolled into view, enough to clear an arrow.
const _revealMargin = 48.0;

/// Home's chips: All, Movies, Series, then the categories A-Z. The row scrolls
/// (swipe; with a mouse arrows and Shift+wheel) and keeps the selected chip in
/// view; the button at its end opens the searchable category list. One row of
/// a few dozen short chips at most, so it is built whole.
class ChipBar extends ConsumerStatefulWidget {
  const ChipBar({super.key});

  @override
  ConsumerState<ChipBar> createState() => _ChipBarState();
}

class _ChipBarState extends ConsumerState<ChipBar> {
  final _scroll = ScrollController();
  final _spots = <String, GlobalKey>{};
  (String?, int)? _revealed;
  bool _back = false, _forward = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  bool _measure(ScrollMetrics m) {
    final back = m.extentBefore > 0.5, forward = m.extentAfter > 0.5;
    if (back != _back || forward != _forward) {
      setState(() {
        _back = back;
        _forward = forward;
      });
    }
    return false;
  }

  void _page(int direction) {
    final p = _scroll.position;
    final to = (p.pixels + direction * p.viewportDimension * 0.75).clamp(
      p.minScrollExtent,
      p.maxScrollExtent,
    );
    unawaited(
      _scroll.animateTo(
        to,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      ),
    );
  }

  /// Scrolls the row, and only the row, until chip [id] shows.
  void _reveal(String id) {
    final chip = _spots[id]?.currentContext?.findRenderObject();
    if (chip == null || !_scroll.hasClients) return;
    final viewport = RenderAbstractViewport.of(chip);
    final p = _scroll.position;
    final latest = viewport.getOffsetToReveal(chip, 0).offset - _revealMargin;
    final earliest = viewport.getOffsetToReveal(chip, 1).offset + _revealMargin;
    final to = p.pixels > latest
        ? latest
        : p.pixels < earliest
        ? earliest
        : p.pixels;
    final clamped = to.clamp(p.minScrollExtent, p.maxScrollExtent);
    if (clamped != p.pixels) _scroll.jumpTo(clamped);
  }

  @override
  Widget build(BuildContext context) {
    final category = ref.watch(selectedCategoryProvider);
    final kind = ref.watch(homeKindProvider);
    final categories = [...?ref.watch(categoriesProvider).value]
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    _Chip ofKind(String id, String label, TitleKind k) => (
      id: id,
      label: label,
      selected: kind == k,
      pick: () => pickHomeChip(ref, kind: k),
    );
    final chips = <_Chip>[
      (
        id: 'all',
        label: 'All',
        selected: category == null && kind == null,
        pick: () => pickHomeChip(ref),
      ),
      ofKind('movies', 'Movies', TitleKind.movie),
      ofKind('series', 'Series', TitleKind.series),
      for (final c in categories)
        (
          id: 'category-${c.id}',
          label: c.name,
          selected: category == c.id,
          pick: () => pickHomeChip(ref, categoryId: c.id),
        ),
    ];
    final selected = chips.where((c) => c.selected).firstOrNull?.id;
    // Picked elsewhere (guide, category list) or only now listed.
    if (_revealed != (selected, categories.length)) {
      _revealed = (selected, categories.length);
      if (selected != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _reveal(selected);
        });
      }
    }
    // Opaque: the titles scroll under it.
    return Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: LayoutBuilder(
        builder: (context, c) {
          final edge = gridEdge(c.maxWidth);
          return Padding(
            padding: EdgeInsets.fromLTRB(0, 4, edge > 8 ? edge - 8 : 0, 4),
            child: Row(
              children: [
                Expanded(child: _row(context, chips, edge)),
                IconButton(
                  key: const Key('home-category'),
                  tooltip: 'All categories',
                  icon: const Icon(Icons.keyboard_arrow_down),
                  onPressed: () => unawaited(showCategorySheet(context, ref)),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _row(BuildContext context, List<_Chip> chips, double edge) {
    final row = NotificationListener<ScrollMetricsNotification>(
      onNotification: (n) => _measure(n.metrics),
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: (n) => _measure(n.metrics),
        child: SingleChildScrollView(
          controller: _scroll,
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.only(left: edge),
          child: Row(
            children: [
              for (final c in chips)
                Padding(
                  key: _spots.putIfAbsent(c.id, GlobalKey.new),
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    key: Key('chip-${c.id}'),
                    label: Text(c.label),
                    selected: c.selected,
                    onSelected: (_) => c.pick(),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (!isPointer(context)) return row;
    return Stack(
      children: [
        row,
        if (_back)
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            child: _Arrow(
              key: const Key('chips-back'),
              icon: Icons.chevron_left,
              tooltip: 'Scroll left',
              onPressed: () => _page(-1),
            ),
          ),
        if (_forward)
          Positioned(
            right: 0,
            top: 0,
            bottom: 0,
            child: _Arrow(
              key: const Key('chips-forward'),
              icon: Icons.chevron_right,
              tooltip: 'Scroll right',
              onPressed: () => _page(1),
            ),
          ),
      ],
    );
  }
}

class _Arrow extends StatelessWidget {
  const _Arrow({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Center(
      child: DecoratedBox(
        decoration: t.plain(r: 999, color: t.palette.bar),
        child: IconButton(
          tooltip: tooltip,
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 32, height: 32),
          iconSize: 20,
          icon: Icon(icon),
          onPressed: onPressed,
          style: IconButton.styleFrom(
            shape: RoundedRectangleBorder(borderRadius: t.radius(999)),
          ),
        ),
      ),
    );
  }
}
