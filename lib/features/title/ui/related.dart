import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/layout/adaptive.dart';
import 'package:watchdog/core/ui/horizontal_rail.dart';
import 'package:watchdog/data/models.dart';
import 'package:watchdog/features/browse/ui/title_card.dart';

import '../related_providers.dart';
import 'watch_layout.dart';

/// Room above a card for the lift it gets on hover.
const _liftRoom = 8.0;

/// The related titles of [titleId], or none while they load and when the
/// library has nothing like it (nothing is drawn then, not even the heading).
List<MediaTitle> _related(WidgetRef ref, int titleId) =>
    ref.watch(relatedTitlesProvider(titleId)).value ?? const [];

Widget _heading(BuildContext context) => Padding(
  padding: EdgeInsets.fromLTRB(PagePad.of(context), 16, PagePad.of(context), 4),
  child: Semantics(
    header: true,
    child: const Text(
      'More like this',
      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
    ),
  ),
);

/// "More like this" as one row of poster cards. Tapping one replaces the page
/// (its player is closed first).
class RelatedRail extends ConsumerWidget {
  const RelatedRail(this.titleId, {super.key});
  final int titleId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = _related(ref, titleId);
    if (items.isEmpty) return const SizedBox.shrink();
    final width = isPointer(context) ? 160.0 : 128.0;
    final scaler = MediaQuery.textScalerOf(context);
    // The same card height a poster grid of this width would use.
    final text = 12 + 1.45 * (2 * scaler.scale(13) + scaler.scale(12));
    return Column(
      key: const Key('related'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _heading(context),
        HorizontalRail(
          itemCount: items.length,
          itemWidth: width,
          height: _liftRoom + width * 1.5 + text.ceilToDouble(),
          itemBuilder: (_, i) => Padding(
            padding: const EdgeInsets.only(top: _liftRoom),
            child: TitleCard(items[i], key: ValueKey('related-${items[i].id}')),
          ),
        ),
      ],
    );
  }
}

/// "More like this" as a poster grid: the side column of a movie, which has no
/// episodes to fill it. A sliver.
class RelatedGrid extends ConsumerWidget {
  const RelatedGrid(this.titleId, {super.key});
  final int titleId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = _related(ref, titleId);
    if (items.isEmpty) return const SliverToBoxAdapter(child: SizedBox());
    final scaler = MediaQuery.textScalerOf(context);
    return SliverMainAxisGroup(
      key: const Key('related'),
      slivers: [
        SliverToBoxAdapter(child: _heading(context)),
        SliverLayoutBuilder(
          builder: (context, c) {
            final spec = PosterGridSpec.of(c.crossAxisExtent, scaler);
            return SliverPadding(
              padding: EdgeInsets.fromLTRB(spec.padding, 4, spec.padding, 0),
              sliver: SliverGrid.builder(
                gridDelegate: spec.delegate,
                itemCount: items.length,
                itemBuilder: (_, i) => TitleCard(
                  items[i],
                  key: ValueKey('related-${items[i].id}'),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}
