import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watchdog/core/layout/adaptive.dart';
import 'package:watchdog/core/theme/app_theme.dart';
import 'package:watchdog/core/ui/actions_menu.dart';
import 'package:watchdog/core/ui/hover_frame.dart';
import 'package:watchdog/data/models.dart';
import 'package:watchdog/features/browse/browse_providers.dart';
import 'package:watchdog/features/browse/title_actions.dart';
import 'package:watchdog/features/browse/ui/app_image.dart';
import 'package:watchdog/tmdb/tmdb_images.dart';

import 'title_tile.dart';

/// A TMDB poster is asked for in the larger size only for a card at least this
/// wide that the list size (185 px) would have to be stretched far to fill.
const _largeCard = 160.0, _listPosterReach = 240.0;

/// Decode width for artwork shown [width] logical pixels wide: its physical
/// width rounded up to a 120 px step, so resizing rarely decodes again.
int artDecodeWidth(double width, double dpr) =>
    math.max(1, (width * dpr / 120).ceil()) * 120;

/// [artDecodeWidth] for a poster on this screen. With touch it is at most twice
/// the logical width, to the nearest step: a phone's screen is far denser than
/// its memory is generous, and a grid holds many posters.
int posterDecodeWidth(BuildContext c, double width) {
  final dpr = MediaQuery.devicePixelRatioOf(c);
  if (isPointer(c)) return artDecodeWidth(width, dpr);
  return math.max(1, (width * math.min(dpr, 2) / 120).round()) * 120;
}

/// The poster of [t] for artwork [width] wide: the server's own, else TMDB's.
String? cardPosterUrl(MediaTitle t, double width, double dpr) =>
    t.posterUrl ??
    tmdbImageUrl(
      t.tmdbPosterPath,
      width >= _largeCard && width * dpr > _listPosterReach
          ? TmdbImageSize.posterCard
          : TmdbImageSize.poster,
    );

/// Stands in for artwork that is missing or not loaded yet.
class NoPoster extends StatelessWidget {
  const NoPoster({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ColoredBox(
      color: cs.surfaceContainerHigh,
      child: Center(
        child: Icon(Icons.movie_outlined, color: cs.onSurfaceVariant),
      ),
    );
  }
}

/// The play mark over artwork; [highlighted] under the mouse.
class PlayGlyph extends StatelessWidget {
  const PlayGlyph({super.key, this.highlighted = false});
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: t.badge,
        borderRadius: t.radius(999),
        border: Border.all(
          color: highlighted ? t.accent : Colors.transparent,
          width: t.box ? 2 : 1,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Icon(
          Icons.play_arrow,
          size: 24,
          color: highlighted ? t.accent : t.palette.text,
        ),
      ),
    );
  }
}

/// [child] with a menu (long-press, right-click, Menu key) and Shift+Enter for
/// [onPlay] while something inside has the focus.
class PlayRegion extends StatelessWidget {
  const PlayRegion({
    super.key,
    required this.onPlay,
    required this.actions,
    required this.child,
  });
  final VoidCallback onPlay;
  final List<MenuAction> Function() actions;
  final Widget child;

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(
        LogicalKeyboardKey.enter,
        shift: true,
        includeRepeats: false,
      ): onPlay,
      const SingleActivator(
        LogicalKeyboardKey.numpadEnter,
        shift: true,
        includeRepeats: false,
      ): onPlay,
    },
    child: ContextMenuRegion(actions: actions, child: child),
  );
}

/// The overflow button: the same [actions] as long-press and right-click.
class OverflowButton extends StatelessWidget {
  const OverflowButton(this.actions, {super.key, this.size});
  final List<MenuAction> Function() actions;

  /// Null: a normal icon button.
  final Size? size;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Actions',
    // Small: the mark sits at the top, clear of the line under the name.
    padding: size == null
        ? null
        : EdgeInsets.only(top: 3, left: size!.width - _menu.width),
    alignment: size == null ? null : Alignment.topCenter,
    iconSize: size == null ? null : 18,
    style: size == null
        ? null
        : IconButton.styleFrom(
            minimumSize: Size.zero,
            fixedSize: size,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            shape: RoundedRectangleBorder(
              borderRadius: context.tokens.radius(8),
            ),
          ),
    icon: const Icon(Icons.more_vert),
    // This context: the popup hangs from the button.
    onPressed: () => unawaited(showActions(context, actions())),
  );
}

/// The overflow button beside a card's name; a larger target for a finger, with
/// the icon in the same place.
const _menu = Size(32, 36), _touchMenu = Size(44, 44);

/// What a poster card and a resume card share: artwork over text, read by a
/// screen reader as one [label]led button plus the overflow button; a menu
/// (long-press, right-click, Menu key, overflow); Enter and Shift+Enter; and
/// the hover and focus look. Fills the width it is given.
class CardFrame extends StatefulWidget {
  const CardFrame({
    super.key,
    required this.label,
    required this.onTap,
    required this.onPlay,
    required this.actions,
    required this.aspectRatio,
    required this.art,
    required this.name,
    required this.meta,
  });
  final String label;
  final VoidCallback onTap, onPlay;
  final List<MenuAction> Function() actions;

  /// Width / height of the artwork.
  final double aspectRatio;
  final Widget Function(BuildContext context, double width, bool hovered) art;

  /// Under the artwork, with the overflow button beside it.
  final WidgetBuilder name;

  /// The line below the name, as wide as the card ([width]).
  final Widget Function(BuildContext context, double width) meta;

  @override
  State<CardFrame> createState() => _CardFrameState();
}

class _CardFrameState extends State<CardFrame> {
  // Tracked here: the overflow button lies over the frame, not inside it.
  bool _hovered = false;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      final artHeight = width / widget.aspectRatio;
      return MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Stack(
          children: [
            MergeSemantics(
              child: PlayRegion(
                onPlay: widget.onPlay,
                actions: widget.actions,
                child: HoverFrame(
                  onTap: widget.onTap,
                  builder: (context, _, focused) => Semantics(
                    label: widget.label,
                    excludeSemantics: true,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          height: artHeight,
                          child: _Art(
                            hovered: _hovered,
                            focused: focused,
                            child: widget.art(context, width, _hovered),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Padding(
                          padding: EdgeInsets.only(right: _menu.width - 2),
                          child: widget.name(context),
                        ),
                        widget.meta(context, width),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: artHeight + 4,
              right: 0,
              child: OverflowButton(
                widget.actions,
                size: isPointer(context) ? _menu : _touchMenu,
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// Box: an accent border under the mouse or the focus. Rounded: the mouse lifts
/// the artwork, the focus rings it.
class _Art extends StatelessWidget {
  const _Art({
    required this.hovered,
    required this.focused,
    required this.child,
  });
  final bool hovered, focused;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final radius = t.radius(10);
    final ring = focused || (t.box && hovered);
    final lift = !t.box && hovered;
    // Every property stays non-null, so the artwork is never remounted.
    return AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      transform: Matrix4.translationValues(0, lift ? -4 : 0, 0),
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          if (lift)
            BoxShadow(
              color: Theme.of(context).colorScheme.shadow
                  .withValues(alpha: 0.35),
              blurRadius: 12,
              offset: const Offset(0, 6),
            ),
        ],
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: radius,
        border: Border.all(
          color: ring ? t.accent : Colors.transparent,
          width: 2,
        ),
      ),
      child: ClipRRect(borderRadius: radius, child: child),
    );
  }
}

/// A title in a poster grid: 2:3 poster with a quality or Series badge, up to
/// two lines of name, "category · year" and an overflow button. A tap or click
/// opens the title page, which waits for Play.
class TitleCard extends ConsumerWidget {
  const TitleCard(this.title, {super.key, this.query = ''});
  final MediaTitle title;

  /// Its first match in the name is picked out.
  final String query;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = title;
    final category =
        ref.watch(
          categoriesProvider.select(
            (v) =>
                v.value?.where((c) => c.id == t.categoryId).firstOrNull?.name,
          ),
        ) ??
        t.language;
    final year = t.year == null
        ? null
        : t.yearEnd != null && t.yearEnd != t.year
        ? '${t.year}-${t.yearEnd}'
        : '${t.year}';
    final badge = t.kind == TitleKind.series
        ? 'Series'
        : t.quality == null
        ? null
        : t.quality! >= 2160
        ? '4K'
        : '${t.quality}p';
    return CardFrame(
      label: [t.name, ?category, ?year, ?badge].join(', '),
      onTap: () => openTitle(context, t),
      onPlay: () => unawaited(playTitle(context, t)),
      actions: () => titleMenu(context, ref, t),
      aspectRatio: 2 / 3,
      art: (context, width, hovered) {
        final dpr = MediaQuery.devicePixelRatioOf(context);
        final url = cardPosterUrl(t, width, dpr);
        return Stack(
          fit: StackFit.expand,
          children: [
            if (url == null)
              const NoPoster()
            else
              AppImage(
                url,
                width: width,
                height: width * 1.5,
                cacheWidth: posterDecodeWidth(context, width),
                fallback: const NoPoster(),
              ),
            if (badge != null)
              Positioned(right: 6, bottom: 6, child: PosterBadge(badge)),
            if (hovered) const Center(child: PlayGlyph(highlighted: true)),
          ],
        );
      },
      name: (context) {
        Widget name = highlighted(
          context,
          t.name,
          query,
          style: const TextStyle(
            fontSize: 13,
            height: 1.35,
            fontWeight: FontWeight.w600,
          ),
        );
        if (isPointer(context)) {
          name = Tooltip(
            message: t.name,
            waitDuration: const Duration(milliseconds: 700),
            excludeFromSemantics: true,
            child: name,
          );
        }
        return name;
      },
      meta: (context, width) {
        final muted = Theme.of(context).colorScheme.onSurfaceVariant;
        final style = TextStyle(fontSize: 12, height: 1.35, color: muted);
        Widget line(String text) => Text(
          text,
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          style: style,
        );
        return Row(
          children: [
            // The category gives way first, so the year stays readable.
            if (category != null) Flexible(child: line(category)),
            if (year != null)
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: width),
                child: line(category == null ? year : ' · $year'),
              ),
          ],
        );
      },
    );
  }
}
