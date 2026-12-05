import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/layout/adaptive.dart';
import 'package:watchdog/core/theme/app_theme.dart';
import 'package:watchdog/core/ui/horizontal_rail.dart';
import 'package:watchdog/core/ui/page_scaffold.dart';
import 'package:watchdog/data/models.dart';
import 'package:watchdog/features/browse/browse_providers.dart';
import 'package:watchdog/features/browse/title_actions.dart';
import 'package:watchdog/features/browse/ui/app_image.dart';
import 'package:watchdog/features/browse/ui/format.dart';
import 'package:watchdog/features/browse/ui/title_card.dart';
import 'package:watchdog/features/browse/ui/title_grid.dart';

/// Space above a card in the rail for the Rounded hover lift.
const _liftRoom = 4.0;

/// Card widths in the rail: by content width, narrowest first.
double _railCardWidth(double contentWidth) => contentWidth < 600
    ? 208
    : contentWidth < 960
    ? 232
    : 256;

/// Narrowest card of the "See all" grid.
const _gridCardMin = 256.0;

/// Height of a [ResumeCard] [width] wide: 16:9 artwork over two lines, never
/// less than the overflow button needs.
double resumeCardHeight(double width, TextScaler scaler) =>
    width * 9 / 16 +
    8 +
    math.max(36, (1.35 * (scaler.scale(14) + scaler.scale(12))).ceilToDouble());

/// A continue-watching entry: 16:9 artwork with a progress bar. A tap or click
/// plays at once; the menu has Resume, Open title and Mark watched.
class ResumeCard extends StatelessWidget {
  const ResumeCard(this.item, {super.key});
  final ResumeItem item;

  @override
  Widget build(BuildContext context) {
    final meta = resumeMeta(item);
    void play() => unawaited(playResume(context, item));
    return CardFrame(
      label: '${item.title.name}, $meta',
      onTap: play,
      onPlay: play,
      actions: () => resumeMenu(context, item),
      aspectRatio: 16 / 9,
      art: (_, width, hovered) => _ResumeArt(item, width, hovered),
      name: (_) => Text(
        item.title.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontSize: 14,
          height: 1.35,
          fontWeight: FontWeight.w600,
        ),
      ),
      meta: (context, _) => Text(
        meta,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 12,
          height: 1.35,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// The poster sharp in the middle of a dimmed, stretched copy of itself.
class _ResumeArt extends StatelessWidget {
  const _ResumeArt(this.item, this.width, this.hovered);
  final ResumeItem item;
  final double width;
  final bool hovered;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final posterWidth = width * 9 / 16 * 2 / 3;
    final url = cardPosterUrl(item.title, posterWidth, dpr);
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: t.palette.card),
        if (url != null) ...[
          // Small on purpose: it is only a wash of colour.
          AppImage(url, cacheWidth: 120, fallback: const SizedBox.shrink()),
          ColoredBox(color: t.palette.bar.withValues(alpha: 0.65)),
        ],
        Center(
          child: AspectRatio(
            aspectRatio: 2 / 3,
            child: url == null
                ? const NoPoster()
                : AppImage(
                    url,
                    cacheWidth: posterDecodeWidth(context, posterWidth),
                    fallback: const NoPoster(),
                  ),
          ),
        ),
        Center(child: PlayGlyph(highlighted: hovered)),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: LinearProgressIndicator(
            value: item.state.fraction,
            minHeight: 4,
            backgroundColor: t.border,
          ),
        ),
      ],
    );
  }
}

/// "Section title ........ See all" row, lined up with the grid under it.
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.onSeeAll, this.trailing});
  final String title;
  final VoidCallback? onSeeAll;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final edge = gridEdge(c.maxWidth);
      return Padding(
        padding: EdgeInsets.fromLTRB(edge, 12, math.max(0, edge - 8), 4),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 40),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              if (onSeeAll != null)
                TextButton(onPressed: onSeeAll, child: const Text('See all')),
              ?trailing,
            ],
          ),
        ),
      );
    },
  );
}

/// Every continue-watching entry, as a grid.
class ContinueAllScreen extends ConsumerWidget {
  const ContinueAllScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(continueWatchingProvider).value ?? const [];
    return PageScaffold(
      title: 'Continue watching',
      body: items.isEmpty
          ? const Center(child: Text('Nothing to continue.'))
          : LayoutBuilder(
              builder: (context, c) {
                final spec = PosterGridSpec.of(
                  c.maxWidth,
                  TextScaler.noScaling,
                );
                final inner = c.maxWidth - 2 * spec.padding;
                final columns = math.max(
                  1,
                  ((inner + spec.gap) / (_gridCardMin + spec.gap)).floor(),
                );
                final width = (inner - (columns - 1) * spec.gap) / columns;
                return GridView.builder(
                  padding: EdgeInsets.fromLTRB(
                    spec.padding,
                    8,
                    spec.padding,
                    24 + MediaQuery.paddingOf(context).bottom,
                  ),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    mainAxisExtent: resumeCardHeight(
                      width,
                      MediaQuery.textScalerOf(context),
                    ),
                    mainAxisSpacing: spec.gap,
                    crossAxisSpacing: spec.gap,
                  ),
                  itemCount: items.length,
                  itemBuilder: (_, i) =>
                      ResumeCard(items[i], key: ValueKey(items[i].file.id)),
                );
              },
            ),
    );
  }
}

/// The "Continue watching" rail; nothing when there is nothing to continue.
class ContinueRow extends ConsumerWidget {
  const ContinueRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(continueWatchingProvider).value ?? const [];
    if (items.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, c) {
        final width = _railCardWidth(c.maxWidth);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionHeader(
              'Continue watching',
              onSeeAll: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const ContinueAllScreen(),
                ),
              ),
            ),
            HorizontalRail(
              itemCount: items.length,
              itemWidth: width,
              height:
                  _liftRoom +
                  resumeCardHeight(width, MediaQuery.textScalerOf(context)),
              itemBuilder: (_, i) => Padding(
                padding: const EdgeInsets.only(top: _liftRoom),
                child: ResumeCard(items[i], key: ValueKey(items[i].file.id)),
              ),
            ),
          ],
        );
      },
    );
  }
}
